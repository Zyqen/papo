// Mini-roteador HTTP sem dependências (e utilidades usadas no Node e no Cloudflare).
export class HttpError extends Error {
  constructor(status, message, code = undefined) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

export const bad = (msg, code) => new HttpError(400, msg, code);
export const forbidden = (msg = 'Sem permissão.') => new HttpError(403, msg, 'forbidden');
export const notFound = (msg = 'Não encontrado.') => new HttpError(404, msg, 'not_found');

export class Router {
  constructor() {
    this.routes = [];
  }
  add(method, pattern, handler, opts = {}) {
    const keys = [];
    const re = new RegExp(
      '^' + pattern.replace(/:(\w+)/g, (_, k) => {
        keys.push(k);
        return '([^/]+)';
      }) + '/?$',
    );
    this.routes.push({ method, re, keys, handler, auth: opts.auth !== false, raw: !!opts.raw });
  }
  get(p, h, o) { this.add('GET', p, h, o); }
  post(p, h, o) { this.add('POST', p, h, o); }
  patch(p, h, o) { this.add('PATCH', p, h, o); }
  put(p, h, o) { this.add('PUT', p, h, o); }
  delete(p, h, o) { this.add('DELETE', p, h, o); }

  match(method, pathname) {
    let pathMatched = false;
    for (const r of this.routes) {
      const m = r.re.exec(pathname);
      if (!m) continue;
      pathMatched = true;
      if (r.method !== method) continue;
      const params = {};
      r.keys.forEach((k, i) => (params[k] = decodeURIComponent(m[i + 1])));
      return { route: r, params };
    }
    return pathMatched ? { methodNotAllowed: true } : null;
  }
}

export function readBody(req, limit) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    let done = false;
    req.on('data', (c) => {
      if (done) return;
      size += c.length;
      if (size > limit) {
        done = true;
        reject(new HttpError(413, 'Arquivo ou mensagem grande demais.', 'too_large'));
        req.resume();
        return;
      }
      chunks.push(c);
    });
    req.on('end', () => {
      if (!done) {
        done = true;
        resolve(Buffer.concat(chunks));
      }
    });
    req.on('error', (e) => {
      if (!done) {
        done = true;
        reject(e);
      }
    });
  });
}

export function sendJson(res, status, body) {
  const data = body === undefined ? '' : JSON.stringify(body);
  res.writeHead(status, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(data),
    'Cache-Control': 'no-store',
  });
  res.end(data);
}

/** Limitador simples por chave (ex.: IP) com janela deslizante. */
export class RateLimiter {
  constructor(max, windowMs) {
    this.max = max;
    this.windowMs = windowMs;
    this.hits = new Map();
  }
  /** Ainda pode? (sem contar esta vez) */
  allowed(key) {
    const now = Date.now();
    const arr = (this.hits.get(key) ?? []).filter((t) => now - t <= this.windowMs);
    return arr.length < this.max;
  }
  /** Esquece as tentativas (ex.: acertou a senha). */
  reset(key) {
    this.hits.delete(key);
  }
  check(key) {
    const now = Date.now();
    let arr = this.hits.get(key);
    if (!arr) {
      arr = [];
      this.hits.set(key, arr);
    }
    while (arr.length && now - arr[0] > this.windowMs) arr.shift();
    if (arr.length >= this.max) return false;
    arr.push(now);
    if (this.hits.size > 10000) {
      for (const [k, v] of this.hits) if (!v.length || now - v[v.length - 1] > this.windowMs) this.hits.delete(k);
    }
    return true;
  }
}

// ---------------- arquivos enviados ----------------
/** Nome válido de arquivo enviado ("3f9a...c1.png"). */
export const UPLOAD_FILE_RE = /^[A-Za-z0-9_-]+\.[a-z0-9]{1,8}$/;

/** Tipos que o navegador/app pode mostrar direto; o resto é baixado como anexo. */
export const INLINE_TYPES = {
  png: 'image/png',
  jpg: 'image/jpeg',
  jpeg: 'image/jpeg',
  gif: 'image/gif',
  webp: 'image/webp',
  mp4: 'video/mp4',
  webm: 'video/webm',
  mov: 'video/quicktime',
  mp3: 'audio/mpeg',
  ogg: 'audio/ogg',
  wav: 'audio/wav',
  m4a: 'audio/mp4',
};

/** Cabeçalhos seguros para servir um arquivo enviado por alguém. */
export function uploadHeaders(file) {
  const ext = file.slice(file.lastIndexOf('.') + 1);
  const type = INLINE_TYPES[ext];
  const headers = {
    'Content-Type': type ?? 'application/octet-stream',
    'X-Content-Type-Options': 'nosniff',
    'Content-Security-Policy': "default-src 'none'; sandbox",
    'Cache-Control': 'public, max-age=31536000, immutable',
    'Accept-Ranges': 'bytes',
  };
  if (!type) headers['Content-Disposition'] = 'attachment';
  return headers;
}

/** Lê o cabeçalho Range ("bytes=0-99"). Devolve { start, end } (start > end = inválido) ou null. */
export function parseRange(header, size) {
  const range = /^bytes=(\d*)-(\d*)$/.exec(header ?? '');
  if (!range || (range[1] === '' && range[2] === '')) return null;
  let start = range[1] === '' ? size - Number(range[2]) : Number(range[1]);
  let end = range[1] !== '' && range[2] !== '' ? Number(range[2]) : size - 1;
  if (start < 0) start = 0;
  if (end >= size) end = size - 1;
  return { start, end };
}
