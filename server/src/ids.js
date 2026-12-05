// Geração de IDs e códigos de convite (funciona no Node e no Cloudflare).

function randomU32() {
  return crypto.getRandomValues(new Uint32Array(1))[0];
}

let lastTs = 0;
let seq = 0;
/** IDs ordenáveis por tempo (como os "snowflakes"): 9 chars de tempo + 3 de sequência + 6 aleatórios. */
export function newId() {
  const now = Date.now();
  if (now === lastTs) {
    seq++;
  } else {
    lastTs = now;
    seq = 0;
  }
  const rand = randomU32().toString(36).padStart(7, '0').slice(-6);
  return now.toString(36).padStart(9, '0') + seq.toString(36).padStart(3, '0') + rand;
}

export function newInviteCode() {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789';
  const bytes = crypto.getRandomValues(new Uint8Array(8));
  let out = '';
  for (const b of bytes) out += alphabet[b % alphabet.length];
  return out;
}

/** Texto aleatório em hexadecimal (ex.: nomes de arquivos enviados). */
export function randomHex(bytes) {
  return [...crypto.getRandomValues(new Uint8Array(bytes))].map((b) => b.toString(16).padStart(2, '0')).join('');
}

/** Inteiro aleatório em [min, max). */
export function randomInt(min, max) {
  return min + (randomU32() % (max - min));
}
