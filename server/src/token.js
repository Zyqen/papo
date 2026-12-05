// Tokens de sessão (JWT HS256) sem dependências: funciona no Node e no Cloudflare.
import { createHmac, timingSafeEqual } from 'node:crypto';
import { Buffer } from 'node:buffer';

// A sessão vale 1 ano e o app pede uma nova a cada vez que abre (/api/auth/refresh),
// então quem usa o Papo de vez em quando nunca precisa entrar de novo.
const SESSION_TTL_S = 365 * 24 * 60 * 60;
// O "bilhete" entre a senha certa e o código da verificação em 2 etapas vale 10 minutos.
const TICKET_TTL_S = 10 * 60;
const TOUCH_EVERY_MS = 5 * 60 * 1000; // atualiza o "visto por último" do aparelho no máximo a cada 5 min
const HEADER = Buffer.from(JSON.stringify({ alg: 'HS256', typ: 'JWT' })).toString('base64url');

const sign = (data, secret) => createHmac('sha256', secret).update(data).digest('base64url');
// Bilhetes usam outra chave: nunca servem como sessão (e vice-versa).
const ticketKey = (cfg) => `${cfg.jwtSecret}:2fa-ticket`;

function encode(claims, secret) {
  const payload = Buffer.from(JSON.stringify(claims)).toString('base64url');
  const data = `${HEADER}.${payload}`;
  return `${data}.${sign(data, secret)}`;
}

/** Confere assinatura e validade. Devolve o conteúdo ou null. */
function decode(token, secret) {
  if (typeof token !== 'string') return null;
  const parts = token.split('.');
  if (parts.length !== 3) return null;
  try {
    const header = JSON.parse(Buffer.from(parts[0], 'base64url').toString('utf8'));
    if (header.alg !== 'HS256') return null;
    const expected = Buffer.from(sign(`${parts[0]}.${parts[1]}`, secret));
    const given = Buffer.from(parts[2]);
    if (given.length !== expected.length || !timingSafeEqual(given, expected)) return null;
    const payload = JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8'));
    if (typeof payload.exp === 'number' && payload.exp * 1000 < Date.now()) return null;
    return typeof payload.sub === 'string' ? payload : null;
  } catch {
    return null;
  }
}

/**
 * Cria o token de uma sessão (aparelho) de um usuário (linha do banco). "pv" marca a
 * senha atual: quando a senha é trocada, as sessões antigas deixam de valer.
 */
export function signToken(cfg, user, sessionId) {
  const now = Math.floor(Date.now() / 1000);
  const claims = { sub: user.id, iat: now, exp: now + SESSION_TTL_S };
  if (user.pwd_changed_at) claims.pv = Number(user.pwd_changed_at);
  if (sessionId) claims.sid = sessionId;
  return encode(claims, cfg.jwtSecret);
}

/** Devolve o id do usuário se o token for válido (assinatura e validade), senão null. */
export function tokenUserId(cfg, token) {
  const p = decode(token, cfg.jwtSecret);
  return p && !p.typ ? p.sub : null;
}

/**
 * Usuário dono do token (com "session_id" = aparelho), ou null.
 * Deixa de valer quando: a senha foi trocada, o aparelho foi desconectado, ou (para os
 * tokens antigos, sem aparelho) a pessoa usou "desconectar todos os outros aparelhos".
 */
export function verifyToken(cfg, model, token) {
  const payload = decode(token, cfg.jwtSecret);
  if (!payload || payload.typ) return null;
  const user = model.userRow(payload.sub);
  if (!user) return null;
  if (Number(payload.pv || 0) !== Number(user.pwd_changed_at || 0)) return null;
  if (payload.sid) {
    const s = model.sessionRow(payload.sid);
    if (!s || s.user_id !== user.id) return null;
    const now = Date.now();
    if (now - s.last_seen_at > TOUCH_EVERY_MS) model.touchSession(s.id, now);
    return { ...user, session_id: s.id };
  }
  if (Number(user.sessions_epoch || 0) !== 0) return null;
  return { ...user, session_id: null };
}

/** Bilhete: a senha estava certa, falta o código da verificação em 2 etapas. */
export function signTicket(cfg, user, method) {
  const now = Math.floor(Date.now() / 1000);
  const claims = { sub: user.id, typ: '2fa', m: method, iat: now, exp: now + TICKET_TTL_S };
  if (user.pwd_changed_at) claims.pv = Number(user.pwd_changed_at);
  return encode(claims, ticketKey(cfg));
}

/** Devolve o usuário do bilhete (se ainda vale), senão null. */
export function verifyTicket(cfg, model, ticket) {
  const payload = decode(ticket, ticketKey(cfg));
  if (!payload || payload.typ !== '2fa') return null;
  const user = model.userRow(payload.sub);
  if (!user) return null;
  if (Number(payload.pv || 0) !== Number(user.pwd_changed_at || 0)) return null;
  return user;
}
