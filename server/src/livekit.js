// Integração com o LiveKit (servidor de mídia de código aberto que faz o áudio,
// o vídeo e o compartilhamento de tela com qualidade alta).
import { AccessToken } from 'livekit-server-sdk';
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import http from 'node:http';
import net from 'node:net';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));

export async function createVoiceToken(cfg, { user, room }) {
  const at = new AccessToken(cfg.livekit.apiKey, cfg.livekit.apiSecret, {
    identity: user.id,
    name: user.display_name,
    metadata: JSON.stringify({ avatarUrl: user.avatar_url ?? null, accent: user.accent ?? 0, username: user.username }),
    ttl: '12h',
  });
  at.addGrant({
    roomJoin: true,
    room,
    canPublish: true,
    canSubscribe: true,
    canPublishData: true,
  });
  return at.toJwt();
}

/** URL que o app deve usar para conectar no LiveKit. */
export function publicLivekitUrl(cfg, req) {
  if (cfg.livekit.publicUrl) return cfg.livekit.publicUrl;
  const proto = String(req.headers['x-forwarded-proto'] ?? (req.socket.encrypted ? 'https' : 'http')).split(',')[0].trim();
  const host = String(req.headers['x-forwarded-host'] ?? req.headers.host ?? `localhost:${cfg.port}`).split(',')[0].trim();
  return `${proto === 'https' ? 'wss' : 'ws'}://${host}`;
}

// ---------------------------------------------------------------------------
// Proxy da sinalização (/rtc) para o LiveKit: assim o app só precisa saber o
// endereço do servidor Papo. A mídia em si vai direto para o LiveKit (UDP/TCP).
// ---------------------------------------------------------------------------
export function proxyUpgrade(cfg, req, socket, head) {
  const target = new URL(cfg.livekit.internalUrl);
  const upstream = net.connect(Number(target.port || 80), target.hostname);
  const onError = () => {
    socket.destroy();
    upstream.destroy();
  };
  upstream.on('error', onError);
  socket.on('error', onError);
  upstream.on('connect', () => {
    let headerText = `${req.method} ${req.url} HTTP/1.1\r\n`;
    for (let i = 0; i < req.rawHeaders.length; i += 2) {
      const k = req.rawHeaders[i];
      if (k.toLowerCase() === 'host') continue;
      headerText += `${k}: ${req.rawHeaders[i + 1]}\r\n`;
    }
    headerText += `Host: ${target.host}\r\n\r\n`;
    upstream.write(headerText);
    if (head?.length) upstream.write(head);
    upstream.pipe(socket);
    socket.pipe(upstream);
  });
}

export function proxyHttp(cfg, req, res) {
  const target = new URL(cfg.livekit.internalUrl);
  const headers = { ...req.headers, host: target.host };
  const p = http.request(
    { hostname: target.hostname, port: target.port || 80, method: req.method, path: req.url, headers },
    (up) => {
      res.writeHead(up.statusCode ?? 502, up.headers);
      up.pipe(res);
    },
  );
  p.on('error', () => {
    if (!res.headersSent) res.writeHead(502, { 'Content-Type': 'text/plain' });
    res.end('Servidor de chamadas (LiveKit) indisponível.');
  });
  req.pipe(p);
}

// ---------------------------------------------------------------------------
// LiveKit embutido: se o binário livekit-server estiver disponível, o Papo o
// inicia sozinho com a configuração certa.
// ---------------------------------------------------------------------------
function findLivekitBinary(cfg) {
  const exe = process.platform === 'win32' ? 'livekit-server.exe' : 'livekit-server';
  const candidates = [
    cfg.livekit.bin,
    path.join(process.cwd(), 'bin', exe),
    path.join(process.cwd(), exe),
    path.join(here, '..', 'bin', exe),
    path.join(path.dirname(process.execPath), exe),
    path.join(path.dirname(process.execPath), 'bin', exe),
  ].filter(Boolean);
  for (const c of candidates) if (fs.existsSync(c)) return c;
  const which = spawnSync(process.platform === 'win32' ? 'where' : 'which', [exe], { encoding: 'utf8' });
  if (which.status === 0) return which.stdout.split(/\r?\n/)[0].trim();
  return null;
}

export function livekitYaml(cfg, { bindLocalOnly = true } = {}) {
  const lk = cfg.livekit;
  const lines = [
    `port: ${lk.port}`,
    'bind_addresses:',
    `  - "${bindLocalOnly ? '127.0.0.1' : '0.0.0.0'}"`,
    'rtc:',
    `  tcp_port: ${lk.rtcTcpPort}`,
    `  udp_port: ${lk.rtcUdpPort}`,
    `  use_external_ip: ${lk.useExternalIp ? 'true' : 'false'}`,
  ];
  if (lk.nodeIp) lines.push(`  node_ip: ${lk.nodeIp}`);
  lines.push(
    'keys:',
    `  ${lk.apiKey}: ${lk.apiSecret}`,
    'room:',
    '  empty_timeout: 300',
    '  departure_timeout: 20',
    '  max_participants: 50',
    'logging:',
    '  level: warn',
    '',
  );
  return lines.join('\n');
}

export function startEmbeddedLivekit(cfg, log) {
  const bin = findLivekitBinary(cfg);
  if (!bin) {
    log.warn(
      '⚠️  livekit-server não encontrado. Chat e amigos funcionam, mas chamadas de voz/vídeo não.\n' +
        '    Coloque o livekit-server na pasta "bin" do servidor (veja o LEIA-ME).',
    );
    return { stop() {}, running: false };
  }
  const confFile = path.join(cfg.dataDir, 'livekit.yaml');
  fs.writeFileSync(confFile, livekitYaml(cfg), { mode: 0o600 });
  let child = null;
  let stopped = false;
  let restarts = 0;
  const start = () => {
    child = spawn(bin, ['--config', confFile], { stdio: ['ignore', 'pipe', 'pipe'] });
    log.info(`🎙️  LiveKit iniciado (${path.basename(bin)}), RTC TCP ${cfg.livekit.rtcTcpPort} / UDP ${cfg.livekit.rtcUdpPort}`);
    const pipe = (stream) =>
      stream.on('data', (b) => {
        for (const line of b.toString().split('\n')) if (line.trim()) log.debug('[livekit] ' + line);
      });
    pipe(child.stdout);
    pipe(child.stderr);
    child.on('exit', (code) => {
      if (stopped) return;
      restarts++;
      const delay = Math.min(30_000, 1000 * 2 ** Math.min(restarts, 5));
      log.warn(`LiveKit saiu (código ${code}); reiniciando em ${Math.round(delay / 1000)}s`);
      setTimeout(() => !stopped && start(), delay).unref?.();
    });
  };
  start();
  return {
    running: true,
    stop() {
      stopped = true;
      child?.kill();
    },
  };
}
