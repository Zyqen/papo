// Papo no Cloudflare (plano grátis, sem cartão): o mesmo servidor do Node, rodando em
// Workers + Durable Objects.
//
//   PapoServer: um único Durable Object com o banco (SQLite), o tempo real (WebSocket)
//               e todas as rotas da API, que são as mesmas do servidor Node (routes.js).
//   PapoFiles:  arquivos enviados (fotos, vídeos...), divididos em pedaços de 1 MB
//               e espalhados por alguns Durable Objects para caber nos limites grátis.
//
// As chamadas de voz/vídeo/tela usam o LiveKit Cloud (também grátis). Configure no painel
// do Cloudflare as variáveis secretas LIVEKIT_URL, LIVEKIT_API_KEY e LIVEKIT_API_SECRET.
import { DurableObject } from 'cloudflare:workers';
import { SCHEMA, migrateSchema } from './schema.js';
import { Model } from './model.js';
import { Hub } from './realtime.js';
import { Router, HttpError, uploadHeaders, parseRange, UPLOAD_FILE_RE } from './http.js';
import { registerRoutes, parseJsonBody } from './routes.js';
import { verifyToken } from './token.js';
import { randomHex } from './ids.js';
import { connect } from 'cloudflare:sockets';
import { mailConfig, smtpSend, lineReader } from './mail.js';

const FILE_SHARDS = 4;
const CHUNK = 1024 * 1024; // o SQLite do Cloudflare aceita no máximo 2 MB por linha
const JSON_LIMIT = 256 * 1024;

const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, PATCH, PUT, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Authorization, Content-Type, X-Filename, Range',
  'Access-Control-Expose-Headers': 'Content-Length, Content-Range, Accept-Ranges',
  'Access-Control-Max-Age': '86400',
};

const HOME_PAGE =
  '<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Papo</title>' +
  '<body style="font-family:sans-serif;background:#0d1117;color:#e6edf3;display:grid;place-items:center;min-height:100vh;margin:0;text-align:center;padding:20px">' +
  '<div><h1>💬 Servidor Papo no ar!</h1><p>No app Papo, use este endereço:</p>' +
  '<p style="font-size:1.3em;font-weight:bold;background:#161b22;border:1px solid #30363d;border-radius:12px;padding:14px 18px;word-break:break-all">__HOST__</p></div>';

function json(status, body) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store', ...CORS },
  });
}

const errorBody = (message, code = null) => ({ error: { message, code } });

function fileStub(env, file) {
  const shard = parseInt(file[0], 16) % FILE_SHARDS || 0;
  return env.FILES.get(env.FILES.idFromName(`files-${shard}`));
}

const log = {
  debug() {},
  info: (...a) => console.log(...a),
  warn: (...a) => console.warn(...a),
  error: (...a) => console.error(...a),
};

// ---------------------------------------------------------------------------
// Porta de entrada: repassa tudo para o Durable Object certo.
// ---------------------------------------------------------------------------
export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS });
    if (url.pathname === '/') {
      const page = HOME_PAGE.replace('__HOST__', url.host);
      return new Response(page, { headers: { 'Content-Type': 'text/html; charset=utf-8' } });
    }
    if (url.pathname.startsWith('/uploads/')) {
      if (request.method !== 'GET' && request.method !== 'HEAD') return json(405, errorBody('Método não permitido.'));
      const file = decodeURIComponent(url.pathname.slice('/uploads/'.length));
      if (!UPLOAD_FILE_RE.test(file)) return new Response('Arquivo não encontrado.', { status: 404, headers: CORS });
      return fileStub(env, file).fetch(`https://arquivos/f/${file}`, { method: request.method, headers: request.headers });
    }
    return env.PAPO.get(env.PAPO.idFromName('papo')).fetch(withPlace(request));
  },
};

/**
 * Cidade/país de onde veio o acesso (do Cloudflare), para a lista de aparelhos e o aviso
 * de novo acesso. Vai num cabeçalho interno (o que vier do app com esse nome é trocado).
 */
function withPlace(request) {
  if ((request.headers.get('upgrade') ?? '').toLowerCase() === 'websocket') return request;
  const cf = request.cf ?? {};
  let country = cf.country ?? '';
  try {
    if (country) country = new Intl.DisplayNames(['pt-BR'], { type: 'region' }).of(country) ?? country;
  } catch {}
  const place = [cf.city, cf.region && cf.region !== cf.city ? cf.region : '', country].filter(Boolean).join(', ');
  const fwd = new Request(request);
  fwd.headers.set('x-papo-place', encodeURIComponent(place.slice(0, 80)));
  return fwd;
}

function placeOf(request) {
  try {
    return decodeURIComponent(request.headers.get('x-papo-place') ?? '').replace(/[\u0000-\u001f\u007f]/g, '').slice(0, 80);
  } catch {
    return '';
  }
}

// ---------------------------------------------------------------------------
// Banco, tempo real e API.
// ---------------------------------------------------------------------------
/** Mesmo formato do banco do Node (get/all/run/tx), em cima do SQLite do Durable Object. */
function doDb(storage) {
  const sql = storage.sql;
  return {
    get: (q, ...p) => sql.exec(q, ...p).toArray()[0],
    all: (q, ...p) => sql.exec(q, ...p).toArray(),
    run(q, ...p) {
      const cursor = sql.exec(q, ...p);
      cursor.toArray();
      return { changes: cursor.rowsWritten };
    },
    tx: (fn) => storage.transactionSync(fn),
  };
}

/** Envia um e-mail por SMTP com os sockets do Cloudflare (ex.: Gmail na porta 465). */
async function sendMail(mail, msg) {
  const socket = connect({ hostname: mail.host, port: mail.port }, { secureTransport: mail.secure ? 'on' : 'off', allowHalfOpen: false });
  const reader = socket.readable.getReader();
  const writer = socket.writable.getWriter();
  const encoder = new TextEncoder();
  const conn = {
    readLine: lineReader(async () => {
      const { value, done } = await reader.read();
      return done ? null : value;
    }),
    write: (text) => writer.write(encoder.encode(text)),
    close: () => socket.close(),
  };
  let timer;
  const timeout = new Promise((_, reject) => {
    timer = setTimeout(() => reject(new Error('tempo esgotado falando com o servidor de e-mail')), 20_000);
  });
  try {
    await Promise.race([smtpSend(conn, mail, msg), timeout]);
  } finally {
    clearTimeout(timer);
  }
}

async function readText(request, limit) {
  if (Number(request.headers.get('content-length') ?? 0) > limit) throw new HttpError(413, 'Arquivo ou mensagem grande demais.', 'too_large');
  const text = await request.text();
  if (text.length > limit) throw new HttpError(413, 'Arquivo ou mensagem grande demais.', 'too_large');
  return text;
}

export class PapoServer extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    const sql = ctx.storage.sql;
    sql.exec(SCHEMA);
    migrateSchema({ all: (q) => sql.exec(q).toArray(), exec: (q) => sql.exec(q) });
    sql.exec('CREATE TABLE IF NOT EXISTS meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
    // Segredo das sessões: criado na primeira vez e guardado no banco.
    let secret = env.JWT_SECRET || sql.exec("SELECT value FROM meta WHERE key = 'jwt_secret'").toArray()[0]?.value;
    if (!secret) {
      secret = randomHex(48);
      sql.exec("INSERT INTO meta (key, value) VALUES ('jwt_secret', ?)", secret);
    }
    this.cfg = {
      jwtSecret: secret,
      allowRegistration: String(env.ALLOW_REGISTRATION ?? 'true') !== 'false',
      authPerMinute: Number(env.AUTH_PER_MINUTE || 30) || 30,
      maxUploadBytes: Number(env.MAX_UPLOAD_MB || 25) * 1024 * 1024,
      livekit: {
        apiKey: String(env.LIVEKIT_API_KEY ?? '').trim(),
        apiSecret: String(env.LIVEKIT_API_SECRET ?? '').trim(),
        publicUrl: String(env.LIVEKIT_URL || env.LIVEKIT_PUBLIC_URL || '').trim(),
      },
    };
    this.db = doDb(ctx.storage);
    this.model = new Model(this.db);
    this.hub = new Hub({ model: this.model, log });
    this.router = new Router();
    const mail = mailConfig((name) => env[name]);
    const mailer = mail ? { send: (msg) => sendMail(mail, msg) } : null;
    registerRoutes(this.router, { cfg: this.cfg, db: this.db, model: this.model, hub: this.hub, files: this.#files(env), mailer,
      background: (p) => this.ctx.waitUntil(p.catch((e) => log.error('Tarefa em segundo plano falhou:', e?.message ?? e))),
    });
  }

  #files(env) {
    const cfg = this.cfg;
    return {
      async save(file, ctx) {
        if (Number(ctx.header('content-length') ?? 0) > cfg.maxUploadBytes) throw new HttpError(413, 'Arquivo ou mensagem grande demais.', 'too_large');
        if (!ctx.request.body) return 0;
        const res = await fileStub(env, file).fetch(`https://arquivos/f/${file}`, {
          method: 'PUT',
          body: ctx.request.body,
          headers: { 'X-Max-Bytes': String(cfg.maxUploadBytes) },
        });
        const data = await res.json().catch(() => ({}));
        if (res.status === 413) throw new HttpError(413, 'Arquivo ou mensagem grande demais.', 'too_large');
        if (res.status === 507) throw new HttpError(507, 'O espaço para arquivos do servidor acabou.', 'storage_full');
        if (!res.ok) throw new Error(`falha ao guardar arquivo: ${res.status}`);
        return data.size ?? 0;
      },
      async exists(file) {
        if (!UPLOAD_FILE_RE.test(file)) return false;
        const res = await fileStub(env, file).fetch(`https://arquivos/f/${file}`, { method: 'HEAD' });
        return res.ok;
      },
    };
  }

  async fetch(request) {
    const url = new URL(request.url);
    if (url.pathname === '/ws') return this.#websocket(request, url);
    try {
      const found = this.router.match(request.method, url.pathname);
      if (!found) throw new HttpError(404, 'Rota não encontrada.', 'not_found');
      if (found.methodNotAllowed) throw new HttpError(405, 'Método não permitido.');
      const { route, params } = found;
      let user = null;
      if (route.auth) {
        const header = request.headers.get('authorization') ?? '';
        const token = header.startsWith('Bearer ') ? header.slice(7) : '';
        user = token ? verifyToken(this.cfg, this.model, token) : null;
        if (!user) throw new HttpError(401, 'Sessão expirada. Entre novamente.', 'unauthorized');
      }
      const result = await route.handler({
        request,
        params,
        user,
        query: url.searchParams,
        ip: request.headers.get('cf-connecting-ip') ?? '',
        place: placeOf(request),
        origin: { proto: url.protocol.replace(':', ''), host: url.host },
        header: (name) => request.headers.get(name) ?? undefined,
        json: async () => parseJsonBody(await readText(request, JSON_LIMIT)),
      });
      if (result && typeof result === 'object' && 'status' in result && 'body' in result) return json(result.status, result.body);
      return json(200, result ?? { ok: true });
    } catch (e) {
      if (e instanceof HttpError) return json(e.status, errorBody(e.message, e.code ?? null));
      log.error('Erro interno:', e?.stack ?? e);
      return json(500, errorBody('Erro interno no servidor.', 'internal'));
    }
  }

  #websocket(request, url) {
    if ((request.headers.get('upgrade') ?? '').toLowerCase() !== 'websocket') {
      return new Response('Use WebSocket.', { status: 426, headers: CORS });
    }
    const user = verifyToken(this.cfg, this.model, url.searchParams.get('token') ?? '');
    if (!user) return new Response('Unauthorized', { status: 401, headers: CORS });

    const [client, server] = Object.values(new WebSocketPair());
    server.accept();
    const conn = {
      send(data) {
        try {
          server.send(data);
        } catch {}
      },
      get open() {
        return server.readyState === 1;
      },
      close() {
        try {
          server.close(1011, 'bye');
        } catch {}
      },
    };
    this.hub.connect(conn, user);
    server.addEventListener('message', (e) => this.hub.message(conn, typeof e.data === 'string' ? e.data : ''));
    server.addEventListener('close', () => {
      this.hub.disconnect(conn);
      try {
        server.close(1000, 'bye');
      } catch {}
    });
    server.addEventListener('error', () => this.hub.disconnect(conn));
    return new Response(null, { status: 101, webSocket: client });
  }
}

// ---------------------------------------------------------------------------
// Arquivos enviados: pedaços de 1 MB numa tabela SQLite.
// ---------------------------------------------------------------------------
class TooLarge extends Error {}

export class PapoFiles extends DurableObject {
  constructor(ctx, env) {
    super(ctx, env);
    ctx.storage.sql.exec(`
      CREATE TABLE IF NOT EXISTS files (
        name       TEXT PRIMARY KEY,
        size       INTEGER NOT NULL,
        created_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS chunks (
        name TEXT NOT NULL,
        idx  INTEGER NOT NULL,
        data BLOB NOT NULL,
        PRIMARY KEY (name, idx)
      );
    `);
  }

  async fetch(request) {
    const name = new URL(request.url).pathname.split('/').pop();
    if (!UPLOAD_FILE_RE.test(name)) return new Response('Arquivo não encontrado.', { status: 404, headers: CORS });
    if (request.method === 'PUT') return this.#put(name, request);
    if (request.method === 'GET' || request.method === 'HEAD') return this.#get(name, request);
    return new Response(null, { status: 405, headers: CORS });
  }

  async #put(name, request) {
    const sql = this.ctx.storage.sql;
    const max = Number(request.headers.get('x-max-bytes')) || 25 * 1024 * 1024;
    const buf = new Uint8Array(CHUNK);
    let fill = 0;
    let idx = 0;
    let size = 0;
    const flush = () => {
      if (!fill) return;
      sql.exec('INSERT INTO chunks (name, idx, data) VALUES (?, ?, ?)', name, idx++, buf.slice(0, fill).buffer);
      fill = 0;
    };
    try {
      const reader = request.body.getReader();
      for (;;) {
        const { done, value } = await reader.read();
        if (done) break;
        size += value.byteLength;
        if (size > max) {
          await reader.cancel().catch(() => {});
          throw new TooLarge();
        }
        let off = 0;
        while (off < value.byteLength) {
          const n = Math.min(CHUNK - fill, value.byteLength - off);
          buf.set(value.subarray(off, off + n), fill);
          fill += n;
          off += n;
          if (fill === CHUNK) flush();
        }
      }
      flush();
      if (size) sql.exec('INSERT INTO files (name, size, created_at) VALUES (?, ?, ?)', name, size, Date.now());
      return Response.json({ size });
    } catch (e) {
      try {
        sql.exec('DELETE FROM chunks WHERE name = ?', name);
      } catch {}
      if (e instanceof TooLarge) return Response.json(errorBody('Arquivo grande demais.', 'too_large'), { status: 413 });
      if (/SQLITE_FULL|full|exceeded/i.test(String(e?.message))) {
        log.warn('Espaço de arquivos cheio:', e.message);
        return Response.json(errorBody('Sem espaço para arquivos.', 'storage_full'), { status: 507 });
      }
      throw e;
    }
  }

  #get(name, request) {
    const sql = this.ctx.storage.sql;
    const file = sql.exec('SELECT size FROM files WHERE name = ?', name).toArray()[0];
    if (!file) return new Response('Arquivo não encontrado.', { status: 404, headers: CORS });
    const size = file.size;
    const headers = { ...uploadHeaders(name), ...CORS };
    let start = 0;
    let end = size - 1;
    let status = 200;
    const range = parseRange(request.headers.get('range'), size);
    if (range) {
      if (range.start > range.end) return new Response(null, { status: 416, headers: { 'Content-Range': `bytes */${size}`, ...CORS } });
      ({ start, end } = range);
      status = 206;
      headers['Content-Range'] = `bytes ${start}-${end}/${size}`;
    }
    headers['Content-Length'] = String(end - start + 1);
    if (request.method === 'HEAD') return new Response(null, { status, headers });

    // FixedLengthStream: o tamanho vai no cabeçalho (o app precisa dele para vídeos).
    let idx = Math.floor(start / CHUNK);
    const lastIdx = Math.floor(end / CHUNK);
    const { readable, writable } = new FixedLengthStream(end - start + 1);
    const chunks = new ReadableStream({
      pull(controller) {
        if (idx > lastIdx) return controller.close();
        const row = sql.exec('SELECT data FROM chunks WHERE name = ? AND idx = ?', name, idx).toArray()[0];
        if (!row) return controller.error(new Error('pedaço do arquivo faltando'));
        const base = idx * CHUNK;
        const from = Math.max(start - base, 0);
        const to = Math.min(end - base + 1, row.data.byteLength);
        controller.enqueue(new Uint8Array(row.data, from, to - from));
        idx++;
      },
    });
    this.ctx.waitUntil(chunks.pipeTo(writable).catch(() => {}));
    return new Response(readable, { status, headers });
  }
}
