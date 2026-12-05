// Tokens de sessão (JWT HS256) sem dependências: funciona no Node e no Cloudflare.
import { createHmac, timingSafeEqual } from 'node:crypto';
import { Buffer } from 'node:buffer';

// A sessão vale 1 ano e o app pede uma nova a cada vez que abre (/api/auth/refresh),
// então quem usa o Papo de vez em quando nunca precisa entrar de novo.
const SESSION_TTL_S = 365 * 24 * 60 * 60;
const HEADER = Buffer.from(JSON.stringify({ alg: 'HS256', typ: 'JWT' })).toString('base64url');

const sign = (data, secret) => createHmac('sha256', secret).update(data).digest('base64url');

/**
 * Cria a sessão de um usuário (linha do banco). "pv" marca a senha atual: quando a
 * senha é trocada, as sessões antigas deixam de valer.
 */
export function signToken(cfg, user) {
  const now = Math.floor(Date.now() / 1000);
  const claims = { sub: user.id, iat: now, exp: now + SESSION_TTL_S };
  if (user.pwd_changed_at) claims.pv = Number(user.pwd_changed_at);
  const payload = Buffer.from(JSON.stringify(claims)).toString('base64url');
  const data = `${HEADER}.${payload}`;
  return `${data}.${sign(data, cfg.jwtSecret)}`;
}

/** Devolve { sub, iat } se o token for válido (assinatura e validade), senão null. */
function tokenPayload(cfg, token) {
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
    return typeof payload.sub === 'string' ? payload : null;
  } catch {
    return null;
  }
}

/** Devolve o id do usuário se o token for válido (assinatura e validade), senão null. */
export function tokenUserId(cfg, token) {
  return tokenPayload(cfg, token)?.sub ?? null;
}

/** Usuário dono do token. Sessões abertas antes de a senha ser trocada deixam de valer. */
export function verifyToken(cfg, model, token) {
  const payload = tokenPayload(cfg, token);
  if (!payload) return null;
  const user = model.userRow(payload.sub);
  if (!user) return null;
  if (Number(payload.pv || 0) !== Number(user.pwd_changed_at || 0)) return null;
  return user;
}
