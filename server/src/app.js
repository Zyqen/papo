// Monta o servidor HTTP + WebSocket do Papo.
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import { WebSocketServer } from 'ws';
import { openDb } from './db.js';
import { Model } from './model.js';
import { Hub, MAX_WS_MESSAGE } from './realtime.js';
import { Router, HttpError, sendJson, readBody, uploadHeaders, parseRange, UPLOAD_FILE_RE } from './http.js';
import { registerRoutes, parseJsonBody } from './routes.js';
import { verifyToken } from './token.js';
import { proxyHttp, proxyUpgrade, startEmbeddedLivekit } from './livekit.js';
import net from 'node:net';
import tls from 'node:tls';
import { mailConfig, smtpSend, lineReader } from './mail.js';


export function makeLogger(level = process.env.LOG_LEVEL ?? 'info') {
  const order = { debug: 0, info: 1, warn: 2, error: 3, silent: 9 };
  const min = order[level] ?? 1;
  const ts = () => new Date().toISOString().slice(11, 19);
  return {
    debug: (...a) => min <= 0 && console.log(ts(), ...a),
    info: (...a) => min <= 1 && console.log(ts(), ...a),
    warn: (...a) => min <= 2 && console.warn(ts(), ...a),
    error: (...a) => min <= 3 && console.error(ts(), ...a),
  };
}

function setCors(res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, PATCH, PUT, DELETE, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Authorization, Content-Type, X-Filename');
  res.setHeader('Access-Control-Max-Age', '86400');
}

function serveUpload(cfg, req, res, pathname) {
  const file = path.basename(decodeURIComponent(pathname));
  const full = path.join(cfg.uploadsDir, file);
  if (!UPLOAD_FILE_RE.test(file) || !fs.existsSync(full)) {
    res.writeHead(404, { 'Content-Type': 'text/plain' });
    return res.end('Arquivo não encontrado.');
  }
  const stat = fs.statSync(full);
  const headers = uploadHeaders(file);
  const range = parseRange(req.headers.range, stat.size);
  if (range) {
    const { start, end } = range;
    if (start > end) {
      res.writeHead(416, { 'Content-Range': `bytes */${stat.size}` });
      return res.end();
    }
    res.writeHead(206, { ...headers, 'Content-Range': `bytes ${start}-${end}/${stat.size}`, 'Content-Length': end - start + 1 });
    if (req.method === 'HEAD') return res.end();
    return fs.createReadStream(full, { start, end }).pipe(res);
  }
  res.writeHead(200, { ...headers, 'Content-Length': stat.size });
  if (req.method === 'HEAD') return res.end();
  fs.createReadStream(full).pipe(res);
}

/** Arquivos enviados, guardados na pasta DATA_DIR/uploads. */
function diskFiles(cfg) {
  return {
    async save(file, ctx) {
      const buf = await readBody(ctx.req, cfg.maxUploadBytes);
      if (buf.length) await fs.promises.writeFile(path.join(cfg.uploadsDir, file), buf);
      return buf.length;
    },
    async exists(file) {
      return fs.existsSync(path.join(cfg.uploadsDir, path.basename(file)));
    },
  };
}

/** Envia um e-mail por SMTP (ex.: Gmail na porta 465). */
function sendMail(mail, msg) {
  return new Promise((resolve, reject) => {
    const socket = mail.secure
      ? tls.connect({ host: mail.host, port: mail.port, servername: mail.host })
      : net.connect({ host: mail.host, port: mail.port });
    socket.setTimeout(20_000, () => socket.destroy(new Error('tempo esgotado falando com o servidor de e-mail')));
    const queue = [];
    const waiting = [];
    let ended = false;
    socket.on('data', (chunk) => (waiting.length ? waiting.shift()(chunk) : queue.push(chunk)));
    socket.on('end', () => {
      ended = true;
      while (waiting.length) waiting.shift()(null);
    });
    socket.on('error', (e) => {
      ended = true;
      reject(e);
      while (waiting.length) waiting.shift()(null);
    });
    const conn = {
      readLine: lineReader(() => (queue.length ? queue.shift() : ended ? null : new Promise((r) => waiting.push(r)))),
      write: (text) => new Promise((ok, fail) => socket.write(text, (e) => (e ? fail(e) : ok()))),
      close: () => socket.end(),
    };
    smtpSend(conn, mail, msg).then(resolve, reject);
  });
}

/** Endereço (protocolo e host) pelo qual o app chegou neste servidor. */
function originOf(cfg, req) {
  const proto = String(req.headers['x-forwarded-proto'] ?? (req.socket.encrypted ? 'https' : 'http')).split(',')[0].trim();
  const host = String(req.headers['x-forwarded-host'] ?? req.headers.host ?? `localhost:${cfg.port}`).split(',')[0].trim();
  return { proto, host };
}

export function createApp(cfg, { log = makeLogger() } = {}) {
  const db = openDb(cfg.dbFile);
  const model = new Model(db);
  const hub = new Hub({ model, log });
  const router = new Router();
  const mail = cfg.mail ?? mailConfig((name) => process.env[name]);
  const mailer = mail ? { send: (msg) => sendMail(mail, msg) } : null;
  registerRoutes(router, { cfg, db, model, hub, files: diskFiles(cfg), mailer });

  // WebSocket do tempo real (biblioteca "ws"), com "ping" para derrubar conexões mortas.
  const wss = new WebSocketServer({ noServer: true, maxPayload: MAX_WS_MESSAGE });
  const heartbeat = setInterval(() => {
    for (const ws of wss.clients) {
      if (ws.isAlive === false) {
        ws.terminate();
        continue;
      }
      ws.isAlive = false;
      try {
        ws.ping();
      } catch {}
    }
  }, 25_000);
  heartbeat.unref?.();
  const acceptSocket = (ws, user) => {
    ws.isAlive = true;
    ws.on('pong', () => (ws.isAlive = true));
    const conn = {
      send: (data) => ws.send(data),
      get open() {
        return ws.readyState === 1;
      },
      close: () => ws.terminate(),
    };
    hub.connect(conn, user);
    ws.on('message', (raw) => hub.message(conn, raw.toString()));
    ws.on('close', () => hub.disconnect(conn));
  };

  const server = http.createServer(async (req, res) => {
    setCors(res);
    const url = new URL(req.url ?? '/', 'http://x');
    const pathname = url.pathname;
    if (req.method === 'OPTIONS') {
      res.writeHead(204);
      return res.end();
    }
    if (pathname === '/rtc' || pathname.startsWith('/rtc/')) return proxyHttp(cfg, req, res);
    if (pathname.startsWith('/uploads/') && (req.method === 'GET' || req.method === 'HEAD')) return serveUpload(cfg, req, res, pathname);
    if (pathname === '/') {
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
      return res.end(
        '<!doctype html><meta charset="utf-8"><title>Papo</title><body style="font-family:sans-serif;background:#0d1117;color:#e6edf3;display:grid;place-items:center;height:100vh;margin:0">' +
          '<div style="text-align:center"><h1>💬 Servidor Papo funcionando</h1><p>Abra o app Papo e use este endereço para conectar.</p></div>',
      );
    }

    try {
      const found = router.match(req.method, pathname);
      if (!found) throw new HttpError(404, 'Rota não encontrada.', 'not_found');
      if (found.methodNotAllowed) throw new HttpError(405, 'Método não permitido.');
      const { route, params } = found;
      let user = null;
      if (route.auth) {
        const header = req.headers.authorization ?? '';
        const token = header.startsWith('Bearer ') ? header.slice(7) : '';
        user = token ? verifyToken(cfg, model, token) : null;
        if (!user) throw new HttpError(401, 'Sessão expirada. Entre novamente.', 'unauthorized');
      }
      const ctx = {
        req,
        res,
        params,
        user,
        query: url.searchParams,
        ip: req.socket.remoteAddress ?? '',
        origin: originOf(cfg, req),
        header: (name) => req.headers[name.toLowerCase()],
        json: async () => parseJsonBody((await readBody(req, 256 * 1024)).toString('utf8')),
      };
      const result = await route.handler(ctx);
      if (res.headersSent) return;
      if (result && typeof result === 'object' && 'status' in result && 'body' in result) {
        sendJson(res, result.status, result.body);
      } else {
        sendJson(res, 200, result ?? { ok: true });
      }
    } catch (e) {
      if (e instanceof HttpError) {
        if (!res.headersSent) sendJson(res, e.status, { error: { message: e.message, code: e.code ?? null } });
      } else {
        log.error('Erro interno:', e);
        if (!res.headersSent) sendJson(res, 500, { error: { message: 'Erro interno no servidor.', code: 'internal' } });
      }
    }
  });

  server.on('upgrade', (req, socket, head) => {
    const url = new URL(req.url ?? '/', 'http://x');
    if (url.pathname === '/rtc' || url.pathname.startsWith('/rtc/')) return proxyUpgrade(cfg, req, socket, head);
    if (url.pathname === '/ws') {
      const user = verifyToken(cfg, model, url.searchParams.get('token') ?? '');
      if (!user) {
        socket.write('HTTP/1.1 401 Unauthorized\r\nConnection: close\r\n\r\n');
        return socket.destroy();
      }
      return wss.handleUpgrade(req, socket, head, (ws) => acceptSocket(ws, user));
    }
    socket.destroy();
  });

  let livekit = { stop() {}, running: false };
  return {
    cfg,
    db,
    model,
    hub,
    server,
    async listen() {
      if (cfg.livekit.embedded) livekit = startEmbeddedLivekit(cfg, log);
      await new Promise((resolve, reject) => {
        server.once('error', reject);
        server.listen(cfg.port, cfg.host, resolve);
      });
      return server.address();
    },
    async close() {
      livekit.stop();
      clearInterval(heartbeat);
      hub.close();
      for (const ws of wss.clients) ws.terminate();
      wss.close();
      await new Promise((r) => server.close(() => r()));
      db.close();
    },
  };
}
