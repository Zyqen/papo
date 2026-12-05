// Envio de e-mail (código de "esqueci a senha") por SMTP, sem dependências.
//
// Funciona com o Gmail usando uma "senha de app" (smtp.gmail.com, porta 465), e com
// qualquer outro provedor SMTP. A conversa SMTP é a mesma no Node e no Cloudflare: só
// muda quem abre a conexão (node:tls ou cloudflare:sockets), passado como "openLine".
import { Buffer } from 'node:buffer';

export const EMAIL_RE = /^[^\s@<>()",;:\\]+@[^\s@<>()",;:\\]+\.[^\s@<>()",;:\\]+$/;

/** Lê a configuração SMTP de variáveis (env do Cloudflare ou process.env). */
export function mailConfig(get) {
  const user = String(get('SMTP_USER') ?? '').trim();
  const pass = String(get('SMTP_PASS') ?? '').replace(/\s+/g, ''); // a senha de app do Google vem com espaços
  if (!user || !pass) return null;
  const port = Number(get('SMTP_PORT') || 465);
  return {
    host: String(get('SMTP_HOST') || 'smtp.gmail.com').trim(),
    port,
    // 465 = TLS direto. Qualquer outra porta: conexão sem TLS (só para testes locais).
    secure: String(get('SMTP_SECURE') ?? (port === 465 ? 'true' : 'false')) !== 'false',
    user,
    pass,
    from: String(get('SMTP_FROM') || user).trim(),
    fromName: String(get('SMTP_FROM_NAME') || 'Papo').trim(),
  };
}

/** "joao@gmail.com" -> "jo***@gmail.com" (para mostrar para onde o código foi). */
export function maskEmail(email) {
  const [name, domain] = String(email).split('@');
  if (!domain) return '***';
  return `${name.slice(0, Math.min(2, name.length))}***@${domain}`;
}

const b64 = (s) => Buffer.from(s, 'utf8').toString('base64');
const wrap76 = (s) => s.replace(/.{1,76}/g, '$&\r\n');
const encodeHeader = (s) => (/^[\x20-\x7e]*$/.test(s) ? s : `=?UTF-8?B?${b64(s)}?=`);

/** Monta a mensagem (cabeçalhos + texto em base64, então nunca há "." solto no início da linha). */
export function buildMessage({ from, fromName, to, subject, text }) {
  const id = `${Date.now().toString(36)}.${Math.random().toString(36).slice(2)}@papo`;
  const headers = [
    `From: ${encodeHeader(fromName)} <${from}>`,
    `To: <${to}>`,
    `Subject: ${encodeHeader(subject)}`,
    `Date: ${new Date().toUTCString().replace('GMT', '+0000')}`,
    `Message-ID: <${id}>`,
    'MIME-Version: 1.0',
    'Content-Type: text/plain; charset=UTF-8',
    'Content-Transfer-Encoding: base64',
  ];
  return `${headers.join('\r\n')}\r\n\r\n${wrap76(b64(text.replace(/\r?\n/g, '\r\n')))}`;
}

class SmtpError extends Error {}

/**
 * Envia um e-mail. "conn" é uma conexão já aberta:
 *   { readLine(): Promise<string|null>, write(texto): Promise, close() }
 */
export async function smtpSend(conn, cfg, { to, subject, text }) {
  const reply = async (expect) => {
    let line;
    let code = '';
    const lines = [];
    do {
      line = await conn.readLine();
      if (line === null) throw new SmtpError('o servidor de e-mail fechou a conexão');
      lines.push(line);
      code = line.slice(0, 3);
    } while (line[3] === '-');
    if (!expect.includes(Number(code))) throw new SmtpError(`resposta inesperada do servidor de e-mail: ${lines.join(' | ')}`);
    return lines;
  };
  const cmd = async (line, expect) => {
    await conn.write(`${line}\r\n`);
    return reply(expect);
  };
  try {
    await reply([220]);
    await cmd('EHLO papo', [250]);
    await cmd(`AUTH PLAIN ${b64(`\0${cfg.user}\0${cfg.pass}`)}`, [235]);
    await cmd(`MAIL FROM:<${cfg.from}>`, [250]);
    await cmd(`RCPT TO:<${to}>`, [250, 251]);
    await cmd('DATA', [354]);
    await cmd(`${buildMessage({ from: cfg.from, fromName: cfg.fromName, to, subject, text })}\r\n.`, [250]);
    await conn.write('QUIT\r\n').catch(() => {});
  } finally {
    try {
      conn.close();
    } catch {}
  }
}

/**
 * Transforma um fluxo de bytes (ReadableStream) em leitura linha a linha.
 * Usado pelas duas versões (Node e Cloudflare).
 */
export function lineReader(readChunk) {
  const decoder = new TextDecoder();
  let buffer = '';
  return async function readLine() {
    for (;;) {
      const i = buffer.indexOf('\n');
      if (i >= 0) {
        const line = buffer.slice(0, i).replace(/\r$/, '');
        buffer = buffer.slice(i + 1);
        return line;
      }
      const chunk = await readChunk();
      if (chunk === null) {
        if (!buffer) return null;
        const rest = buffer;
        buffer = '';
        return rest;
      }
      buffer += decoder.decode(chunk, { stream: true });
      if (buffer.length > 64 * 1024) throw new SmtpError('resposta grande demais do servidor de e-mail');
    }
  };
}

/** Texto do e-mail com o código. */
export function resetEmail(displayName, code) {
  return {
    subject: `Seu código do Papo: ${code}`,
    text:
      `Oi, ${displayName}!\n\n` +
      `Seu código para criar uma nova senha no Papo é:\n\n` +
      `    ${code}\n\n` +
      `Ele vale por 15 minutos. Se não foi você que pediu, pode ignorar este e-mail: ` +
      `sua senha continua a mesma.\n\n— Papo`,
  };
}

/** Texto do e-mail para confirmar o endereço. */
export function verifyEmail(displayName, code) {
  return {
    subject: `Confirme seu e-mail no Papo: ${code}`,
    text:
      `Oi, ${displayName}!\n\n` +
      `Para confirmar que este e-mail é seu, digite este código no Papo:\n\n` +
      `    ${code}\n\n` +
      `Ele vale por 30 minutos. Se você não pediu, pode ignorar este e-mail.\n\n— Papo`,
  };
}

/** Texto do e-mail com o código para entrar (verificação em 2 etapas). */
export function loginCodeEmail(displayName, code) {
  return {
    subject: `Código para entrar no Papo: ${code}`,
    text:
      `Oi, ${displayName}!\n\n` +
      `Alguém (provavelmente você) digitou a sua senha certa no Papo. Para terminar de entrar, use:\n\n` +
      `    ${code}\n\n` +
      `Ele vale por 10 minutos. Se NÃO foi você, troque a sua senha agora: alguém sabe ela.\n\n— Papo`,
  };
}

/** Aviso de que a conta foi acessada num aparelho novo. */
export function loginAlertEmail(displayName, { device, place, when }) {
  const where = [device || 'um aparelho', place].filter(Boolean).join(' — ');
  return {
    subject: 'Novo acesso à sua conta do Papo',
    text:
      `Oi, ${displayName}!\n\n` +
      `Sua conta do Papo acabou de ser acessada:\n\n` +
      `    ${where}\n    ${when}\n\n` +
      `Se foi você, está tudo certo. Se NÃO foi você: abra o Papo, vá em Configurações → ` +
      `Segurança, troque a sua senha e toque em "Desconectar todos os outros aparelhos".\n\n— Papo`,
  };
}
