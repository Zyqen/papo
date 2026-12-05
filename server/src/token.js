// Tokens de sessão (JWT HS256) sem dependências: funciona no Node e no Cloudflare.
import { createHmac, timingSafeEqual } from 'node:crypto';
import { Buffer } from 'node:buffer';

const SESSION_TTL_S = 60 * 24 * 60 * 60; // 60 dias
const HEADER = Buffer.from(JSON.stringify({ alg: 'HS256', typ: 'JWT' })).toString('base64url');

const sign = (data, secret) => createHmac('sha256', secret).update(data).digest('base64url');

export function signToken(cfg, userId) {
  const now = Math.floor(Date.now() / 1000);
  const payload = Buffer.from(JSON.stringify({ sub: userId, iat: now, exp: now + SESSION_TTL_S })).toString('base64url');
  const data = `${HEADER}.${payload}`;
  return `${data}.${sign(data, cfg.jwtSecret)}`;
}

/** Devolve o id do usuário se o token for válido (assinatura e validade), senão null. */
export function tokenUserId(cfg, token) {
  if (typeof token !== 'string') return null;
  const parts = token.split('.');
  if (parts.length !== 3) return null;
  try {
    const header = JSON.parse(Buffer.from(parts[0], 'base64url').toString('utf8'));
    if (header.alg !== 'HS256') return null;
    const expected = Buffer.from(sign(`${parts[0]}.${parts[1]}`, cfg.jwtSecret));
    const given = Buffer.from(parts[2]);
    if (given.length !== expected.length || !timingSafeEqual(given, expected)) return null;
    const payload = JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8'));
    if (typeof payload.exp === 'number' && payload.exp * 1000 < Date.now()) return null;
    return typeof payload.sub === 'string' ? payload.sub : null;
  } catch {
    return null;
  }
}

export function verifyToken(cfg, model, token) {
  const id = tokenUserId(cfg, token);
  return id ? (model.userRow(id) ?? null) : null;
}
