// Segurança da conta: verificação em 2 etapas (app autenticador ou e-mail), códigos de
// recuperação, regras de senha e nome do aparelho. Funciona no Node e no Cloudflare.
import { createHmac, createHash, timingSafeEqual } from 'node:crypto';
import { Buffer } from 'node:buffer';

// ---------------- senhas ----------------

const COMMON_PASSWORDS = new Set([
  '12345678', '123456789', '1234567890', '87654321', '11111111', '00000000', '12341234', '12121212',
  'password', 'password1', 'senha123', 'senha1234', 'senhasenha', 'qwertyui', 'qwerty123', 'abc12345',
  'abcd1234', 'iloveyou', 'teamo123', 'brasil123', 'flamengo', 'corinthians', 'palmeiras', 'gremio123',
  'mudar123', 'admin123', 'papo1234', 'papopapo',
]);

/** Problema da senha nova (texto para mostrar) ou null se está boa. */
export function passwordProblem(password, username = '') {
  if (password.length < 8) return 'A senha precisa ter pelo menos 8 caracteres.';
  const lower = password.toLowerCase();
  if (COMMON_PASSWORDS.has(lower)) return 'Essa senha é muito fácil de adivinhar. Escolha outra.';
  if (/^(.)\1+$/.test(password)) return 'Essa senha é muito fácil de adivinhar. Escolha outra.';
  if (username && lower.includes(username.toLowerCase()) && username.length >= 3) {
    return 'A senha não pode ter o seu nome de usuário.';
  }
  return null;
}

// ---------------- app autenticador (TOTP, RFC 6238) ----------------

const B32 = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

export function base32Encode(bytes) {
  let bits = 0;
  let value = 0;
  let out = '';
  for (const b of bytes) {
    value = (value << 8) | b;
    bits += 8;
    while (bits >= 5) {
      out += B32[(value >>> (bits - 5)) & 31];
      bits -= 5;
    }
  }
  if (bits > 0) out += B32[(value << (5 - bits)) & 31];
  return out;
}

export function base32Decode(text) {
  const clean = text.toUpperCase().replace(/[^A-Z2-7]/g, '');
  let bits = 0;
  let value = 0;
  const out = [];
  for (const ch of clean) {
    value = (value << 5) | B32.indexOf(ch);
    bits += 5;
    if (bits >= 8) {
      out.push((value >>> (bits - 8)) & 255);
      bits -= 8;
    }
  }
  return Buffer.from(out);
}

export const TOTP_STEP_S = 30;

/** Código de 6 números do app autenticador para o intervalo "step". */
export function totpCode(secretB32, step) {
  const msg = Buffer.alloc(8);
  msg.writeUInt32BE(Math.floor(step / 2 ** 32), 0);
  msg.writeUInt32BE(step >>> 0, 4);
  const h = createHmac('sha1', base32Decode(secretB32)).update(msg).digest();
  const o = h[h.length - 1] & 15;
  const n = ((h[o] & 127) << 24) | (h[o + 1] << 16) | (h[o + 2] << 8) | h[o + 3];
  return String(n % 1_000_000).padStart(6, '0');
}

/**
 * Confere o código (aceita o intervalo anterior e o próximo, por causa do relógio do
 * celular). Devolve o intervalo usado, ou null. Códigos de um intervalo <= lastStep
 * já foram usados e são recusados (ninguém reaproveita um código visto por cima do ombro).
 */
export function verifyTotp(secretB32, code, lastStep = 0, nowMs = Date.now()) {
  const c = String(code ?? '').replace(/\D/g, '');
  if (c.length !== 6) return null;
  const now = Math.floor(nowMs / 1000 / TOTP_STEP_S);
  for (const step of [now, now - 1, now + 1]) {
    if (step <= lastStep) continue;
    if (safeEqual(totpCode(secretB32, step), c)) return step;
  }
  return null;
}

export function newTotpSecret() {
  return base32Encode(crypto.getRandomValues(new Uint8Array(20)));
}

/** Link que os apps autenticadores entendem (também vira o QR code). */
export function totpUri(secretB32, account) {
  const label = encodeURIComponent(`Papo:${account}`);
  return `otpauth://totp/${label}?secret=${secretB32}&issuer=Papo&algorithm=SHA1&digits=6&period=${TOTP_STEP_S}`;
}

// ---------------- segredo guardado cifrado ----------------
// O segredo do app autenticador fica cifrado no banco (AES-GCM com uma chave tirada do
// segredo do servidor). Quem só tiver uma cópia do banco não consegue gerar os códigos.

async function secretKey(cfg) {
  const raw = createHash('sha256').update(`${cfg.jwtSecret}:totp-key`).digest();
  return crypto.subtle.importKey('raw', raw, 'AES-GCM', false, ['encrypt', 'decrypt']);
}

export async function sealSecret(cfg, text) {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const data = await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, await secretKey(cfg), new TextEncoder().encode(text));
  return `v1.${Buffer.from(iv).toString('base64url')}.${Buffer.from(data).toString('base64url')}`;
}

export async function openSecret(cfg, sealed) {
  if (!sealed) return null;
  const [v, iv, data] = String(sealed).split('.');
  if (v !== 'v1' || !iv || !data) return null;
  try {
    const plain = await crypto.subtle.decrypt(
      { name: 'AES-GCM', iv: Buffer.from(iv, 'base64url') },
      await secretKey(cfg),
      Buffer.from(data, 'base64url'),
    );
    return new TextDecoder().decode(plain);
  } catch {
    return null;
  }
}

// ---------------- códigos de recuperação ----------------
// 10 códigos de uso único, para entrar se perder o celular. Só o hash fica guardado.

const BACKUP_ALPHABET = 'abcdefghjkmnpqrstuvwxyz23456789';

export function newBackupCodes(count = 10) {
  const codes = [];
  for (let i = 0; i < count; i++) {
    const bytes = crypto.getRandomValues(new Uint8Array(8));
    const s = [...bytes].map((b) => BACKUP_ALPHABET[b % BACKUP_ALPHABET.length]).join('');
    codes.push(`${s.slice(0, 4)}-${s.slice(4)}`);
  }
  return codes;
}

export const normalizeBackupCode = (code) => String(code ?? '').toLowerCase().replace(/[^a-z0-9]/g, '');

export function backupHash(cfg, userId, code) {
  return createHmac('sha256', cfg.jwtSecret).update(`backup:${userId}:${normalizeBackupCode(code)}`).digest('hex');
}

/** Parece um código de recuperação (8 letras/números) e não um código de 6 números? */
export const looksLikeBackupCode = (code) => /^[a-z0-9]{8}$/.test(normalizeBackupCode(code)) && /[a-z]/.test(normalizeBackupCode(code));

// ---------------- utilidades ----------------

export function safeEqual(a, b) {
  const x = Buffer.from(String(a));
  const y = Buffer.from(String(b));
  return x.length === y.length && timingSafeEqual(x, y);
}

/** Nome do aparelho mandado pelo app ("Android · Galaxy A51"), limpo. */
export function deviceName(v) {
  if (typeof v !== 'string') return '';
  return v.replace(/[\u0000-\u001f\u007f]/g, '').trim().slice(0, 64);
}
