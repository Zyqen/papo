// Configuração do servidor Papo.
// Tudo pode ser ajustado por variáveis de ambiente; os segredos são gerados
// automaticamente na primeira execução e guardados em DATA_DIR/secrets.json.
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';

function env(name, fallback) {
  const v = process.env[name];
  return v === undefined || v === '' ? fallback : v;
}

export function loadConfig(overrides = {}) {
  const dataDir = path.resolve(overrides.dataDir ?? env('DATA_DIR', 'data'));
  fs.mkdirSync(dataDir, { recursive: true });
  const uploadsDir = path.join(dataDir, 'uploads');
  fs.mkdirSync(uploadsDir, { recursive: true });

  const secretsFile = path.join(dataDir, 'secrets.json');
  let secrets = {};
  if (fs.existsSync(secretsFile)) {
    try {
      secrets = JSON.parse(fs.readFileSync(secretsFile, 'utf8'));
    } catch {
      secrets = {};
    }
  }
  let changed = false;
  if (!secrets.jwtSecret) {
    secrets.jwtSecret = crypto.randomBytes(48).toString('base64url');
    changed = true;
  }
  if (!secrets.livekitKey) {
    secrets.livekitKey = 'papo_' + crypto.randomBytes(6).toString('hex');
    secrets.livekitSecret = crypto.randomBytes(32).toString('base64url');
    changed = true;
  }
  if (changed) {
    fs.writeFileSync(secretsFile, JSON.stringify(secrets, null, 2), { mode: 0o600 });
  }

  // LIVEKIT_INTERNAL_URL: endereço que ESTE servidor usa para falar com o LiveKit
  // (ex.: http://livekit:7880 no docker-compose). Se não for definido, o Papo
  // inicia o LiveKit embutido (binário livekit-server) em 127.0.0.1:LIVEKIT_PORT.
  const livekitPort = Number(env('LIVEKIT_PORT', 7880));
  const livekitInternal = env('LIVEKIT_INTERNAL_URL', '');

  const cfg = {
    host: env('HOST', '0.0.0.0'),
    port: Number(overrides.port ?? env('PORT', 8080)),
    dataDir,
    uploadsDir,
    dbFile: path.join(dataDir, 'papo.db'),
    jwtSecret: env('JWT_SECRET', secrets.jwtSecret),
    maxUploadBytes: Number(env('MAX_UPLOAD_MB', 50)) * 1024 * 1024,
    allowRegistration: env('ALLOW_REGISTRATION', 'true') !== 'false',
    authPerMinute: Number(env('AUTH_PER_MINUTE', 30)) || 30, // tentativas de entrar/cadastrar por IP, por minuto
    livekit: {
      apiKey: env('LIVEKIT_API_KEY', secrets.livekitKey),
      apiSecret: env('LIVEKIT_API_SECRET', secrets.livekitSecret),
      // URL pública opcional que os apps usam para mídia (ex.: wss://meu.dominio).
      // Quando vazia, os apps usam o mesmo endereço do servidor Papo e este
      // servidor repassa (proxy) a sinalização /rtc para o LiveKit.
      publicUrl: env('LIVEKIT_PUBLIC_URL', ''),
      internalUrl: livekitInternal || `http://127.0.0.1:${livekitPort}`,
      embedded: overrides.embeddedLivekit ?? (livekitInternal === '' && env('LIVEKIT_EMBEDDED', 'true') !== 'false'),
      port: livekitPort,
      rtcTcpPort: Number(env('LIVEKIT_TCP_PORT', 7881)),
      rtcUdpPort: Number(env('LIVEKIT_UDP_PORT', 7882)),
      // IP público/LAN anunciado aos clientes (opcional). Em VPS use o IP público.
      nodeIp: env('NODE_IP', ''),
      useExternalIp: env('LIVEKIT_USE_EXTERNAL_IP', 'false') === 'true',
      bin: env('LIVEKIT_BIN', ''),
    },
    ...overrides.extra,
  };
  return cfg;
}
