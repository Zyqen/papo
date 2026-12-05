// Rotas REST da API do Papo (as mesmas no Node e no Cloudflare).
//
// Cada rota recebe ctx = { params, user, query, json(), header(nome), ip, origin }.
// Os arquivos enviados ficam em "files" = { save(nomeArquivo, ctx) -> bytes, exists(nomeArquivo) }.
import bcrypt from 'bcryptjs';
import { createHmac } from 'node:crypto';
import { newId, newInviteCode, randomHex, randomInt } from './ids.js';
import { HttpError, bad, forbidden, notFound, RateLimiter } from './http.js';
import { publicUser, selfUser } from './model.js';
import { signToken, signTicket, verifyTicket } from './token.js';
import { createVoiceToken, publicLivekitUrl } from './voice.js';
import { EMAIL_RE, maskEmail, resetEmail, verifyEmail, loginCodeEmail, loginAlertEmail } from './mail.js';
import {
  passwordProblem, verifyTotp, newTotpSecret, totpUri, sealSecret, openSecret,
  newBackupCodes, backupHash, looksLikeBackupCode, safeEqual, deviceName,
} from './security.js';

const USERNAME_RE = /^[a-z0-9_.]{3,32}$/;
const UPLOAD_URL_RE = /^\/uploads\/[A-Za-z0-9_-]+\.[a-z0-9]{1,8}$/;
const STATUS_PREFS = ['online', 'idle', 'dnd', 'invisible'];

// Cor do perfil: 0 a 15 (cores prontas) ou 0x1000000 + RGB (qualquer cor).
const CUSTOM_COLOR = 0x1000000;
function profileColor(v) {
  const n = Number(v);
  if (!Number.isInteger(n)) throw bad('Cor inválida.');
  if (n >= 0 && n <= 15) return n;
  if (n >= CUSTOM_COLOR && n <= CUSTOM_COLOR + 0xffffff) return n;
  throw bad('Cor inválida.');
}
// Códigos por e-mail: quanto tempo valem, para cada finalidade.
const CODE_TTL_MS = { reset: 15 * 60 * 1000, verify: 30 * 60 * 1000, login: 10 * 60 * 1000 };
const CODE_MAX_ATTEMPTS = 5; // tentativas erradas por código
const CODES_PER_HOUR = 5; // códigos enviados por conta e finalidade, por hora

export const UPLOAD_TYPES = {
  'image/png': 'png',
  'image/jpeg': 'jpg',
  'image/gif': 'gif',
  'image/webp': 'webp',
  'video/mp4': 'mp4',
  'video/webm': 'webm',
  'video/quicktime': 'mov',
  'audio/mpeg': 'mp3',
  'audio/ogg': 'ogg',
  'audio/wav': 'wav',
  'audio/mp4': 'm4a',
  'application/pdf': 'pdf',
  'text/plain': 'txt',
  'application/zip': 'zip',
};

function str(v, field, { min = 0, max = 1000, trim = true } = {}) {
  if (v === undefined || v === null) v = '';
  if (typeof v !== 'string') throw bad(`Campo "${field}" inválido.`);
  const s = trim ? v.trim() : v;
  if (s.length < min) throw bad(min <= 1 ? `Preencha o campo "${field}".` : `"${field}" precisa ter pelo menos ${min} caracteres.`);
  if (s.length > max) throw bad(`"${field}" pode ter no máximo ${max} caracteres.`);
  return s;
}

/** E-mail opcional: "" ou null = sem e-mail. */
function emailOrNull(v) {
  if (v === undefined || v === null) return null;
  if (typeof v !== 'string') throw bad('E-mail inválido.');
  const e = v.trim().toLowerCase();
  if (!e) return null;
  if (e.length > 254 || !EMAIL_RE.test(e)) throw bad('Esse e-mail não parece certo. Confira e tente de novo.', 'bad_email');
  return e;
}

export { signToken, verifyToken } from './token.js';

/** Converte o corpo de uma requisição (texto) em objeto. */
export function parseJsonBody(text) {
  if (!text) return {};
  try {
    return JSON.parse(text);
  } catch {
    throw bad('JSON inválido.');
  }
}

/** Extensão do arquivo pelo nome ("foto.PNG" -> "png"). */
function extOf(name) {
  const i = name.lastIndexOf('.');
  if (i <= 0) return '';
  return name.slice(i + 1).toLowerCase().replace(/[^a-z0-9]/g, '').slice(0, 8);
}

export function registerRoutes(router, { cfg, db, model, hub, files, mailer = null, background = (p) => p.catch(() => {}) }) {
  const authLimiter = new RateLimiter(cfg.authPerMinute || 30, 60_000);
  const limit = (ctx) => {
    if (!authLimiter.check(ctx.ip || 'x')) throw new HttpError(429, 'Muitas tentativas. Espere um minuto.', 'rate_limited');
  };
  const resetLimiter = new RateLimiter(10, 60_000);
  const emailTaken = (email, exceptId) => {
    const other = email ? model.userByEmail(email) : null;
    return other && other.id !== exceptId;
  };
  const passwordFailures = new RateLimiter(10, 15 * 60_000); // senha errada, por conta
  const codeFailures = new RateLimiter(10, 15 * 60_000); // código errado na 2ª etapa, por conta
  const accountLocked = () =>
    new HttpError(429, 'Muitas tentativas erradas nesta conta. Espere 15 minutos ou use "Esqueci minha senha".', 'account_locked');

  /** Senha nova (cadastro, troca, esqueci a senha): precisa ser forte o bastante. */
  const newPassword = (v, username) => {
    const p = str(v, 'senha', { min: 1, max: 128, trim: false });
    const problem = passwordProblem(p, username);
    if (problem) throw bad(problem, 'weak_password');
    return p;
  };
  /** Confere a senha atual (telas de segurança). Errar muitas vezes trava a conta por 15 min. */
  const requirePassword = async (user, password, label = 'Senha incorreta.') => {
    const p = str(password, 'senha', { min: 1, max: 128, trim: false });
    if (!passwordFailures.allowed(user.id)) throw accountLocked();
    if (!(await bcrypt.compare(p, user.password_hash))) {
      passwordFailures.check(user.id);
      throw bad(label, 'bad_password');
    }
  };

  /** Cria o aparelho (sessão) e o token dele. */
  const startSession = (row, ctx, body) => {
    const sid = model.createSession(row.id, { device: deviceName(body?.device), place: ctx.place ?? '' });
    return { token: signToken(cfg, row, sid), user: selfUser(row), sid };
  };

  /** Entrou: cria o aparelho e, se a pessoa quiser, avisa por e-mail. */
  const finishLogin = (row, ctx, body) => {
    const { token, user } = startSession(row, ctx, body);
    if (mailer && row.login_alerts && row.email && row.email_verified_at) {
      let when = '';
      try {
        when = new Date().toLocaleString('pt-BR', { timeZone: 'America/Sao_Paulo', dateStyle: 'short', timeStyle: 'short' });
      } catch {
        when = new Date().toISOString();
      }
      const msg = loginAlertEmail(row.display_name, { device: deviceName(body?.device), place: ctx.place ?? '', when });
      background(mailer.send({ to: row.email, ...msg }).catch((e) => console.error('Falha no aviso de acesso:', e?.message ?? e)));
    }
    return { token, user };
  };

  /**
   * Senha certa, mas falta o código: devolve um "bilhete" para a segunda etapa (e manda o
   * código por e-mail, se for o caso). Se o e-mail falhar, o bilhete vale do mesmo jeito:
   * dá para entrar com um código de recuperação ou com o último código que chegou.
   */
  const secondStep = async (row) => {
    const method = row.two_factor;
    let emailError = null;
    if (method === 'email') {
      try {
        await sendCode(row, 'login', row.email, (code) => loginCodeEmail(row.display_name, code));
      } catch (e) {
        if (!(e instanceof HttpError)) throw e;
        emailError = e.message;
      }
    }
    return {
      twoFactor: {
        method,
        ticket: signTicket(cfg, row, method),
        email: method === 'email' ? maskEmail(row.email) : null,
        emailError,
      },
    };
  };

  const afterSecurityChange = (userId) => {
    const row = model.userRow(userId);
    hub.send(userId, 'self.update', selfUser(row));
    return selfUser(row);
  };

  // ----- códigos por e-mail (confirmar e-mail, 2ª etapa, esqueci a senha) -----
  const codeHash = (userId, purpose, code) => createHmac('sha256', cfg.jwtSecret).update(`${purpose}:${userId}:${code}`).digest('hex');
  const sendCode = async (user, purpose, to, message) => {
    if (!mailer) throw new HttpError(503, 'O envio de e-mail ainda não foi configurado neste servidor.', 'email_not_configured');
    const now = Date.now();
    const prev = db.get('SELECT * FROM auth_codes WHERE user_id = ? AND purpose = ?', user.id, purpose);
    const freshWindow = !prev || now - prev.window_start > 60 * 60 * 1000;
    const sent = freshWindow ? 0 : prev.sent_count;
    if (sent >= CODES_PER_HOUR) throw new HttpError(429, 'Você já pediu muitos códigos. Espere um pouco e tente de novo.', 'rate_limited');
    const code = String(randomInt(0, 1_000_000)).padStart(6, '0');
    db.run(
      `INSERT INTO auth_codes (user_id, purpose, code_hash, expires_at, attempts, sent_count, window_start) VALUES (?, ?, ?, ?, 0, ?, ?)
       ON CONFLICT(user_id, purpose) DO UPDATE SET code_hash = excluded.code_hash, expires_at = excluded.expires_at, attempts = 0,
         sent_count = excluded.sent_count, window_start = excluded.window_start`,
      user.id, purpose, codeHash(user.id, purpose, code), now + CODE_TTL_MS[purpose], sent + 1, freshWindow ? now : prev.window_start,
    );
    try {
      await mailer.send({ to, ...message(code) });
    } catch (e) {
      console.error('Falha ao enviar e-mail:', e?.message ?? e);
      throw new HttpError(502, 'Não foi possível enviar o e-mail agora. Tente de novo daqui a pouco.', 'email_failed');
    }
  };
  /** Confere o código (lança erro se errado/expirado). Certo: o código é apagado (vale uma vez). */
  const checkCode = (user, purpose, code) => {
    const row = db.get('SELECT * FROM auth_codes WHERE user_id = ? AND purpose = ?', user.id, purpose);
    if (!row || row.expires_at < Date.now()) throw bad('Esse código expirou. Peça um novo.', 'code_expired');
    if (row.attempts >= CODE_MAX_ATTEMPTS) throw bad('Muitas tentativas erradas. Peça um novo código.', 'code_expired');
    if (!safeEqual(codeHash(user.id, purpose, String(code)), row.code_hash)) {
      db.run('UPDATE auth_codes SET attempts = attempts + 1 WHERE user_id = ? AND purpose = ?', user.id, purpose);
      throw bad('Código incorreto. Confira o e-mail e tente de novo.', 'bad_code');
    }
    db.run('DELETE FROM auth_codes WHERE user_id = ? AND purpose = ?', user.id, purpose);
  };

  // ----- verificação em 2 etapas -----
  const backupList = (user) => {
    try {
      const list = JSON.parse(user.backup_codes || '[]');
      return Array.isArray(list) ? list : [];
    } catch {
      return [];
    }
  };
  /** Confere o código da 2ª etapa: app autenticador, e-mail ou código de recuperação. */
  const checkSecondFactor = async (row, code) => {
    if (looksLikeBackupCode(code)) {
      const h = backupHash(cfg, row.id, code);
      const list = backupList(model.userRow(row.id));
      const i = list.findIndex((x) => safeEqual(x, h));
      if (i < 0) return false;
      list.splice(i, 1);
      db.run('UPDATE users SET backup_codes = ? WHERE id = ?', JSON.stringify(list), row.id);
      return true;
    }
    const digits = code.replace(/\D/g, '');
    if (row.two_factor === 'totp') {
      const secret = await openSecret(cfg, row.totp_secret);
      if (!secret) return false;
      // Relê o último código usado depois do "await": o mesmo código não entra duas vezes.
      const step = verifyTotp(secret, digits, model.userRow(row.id).totp_last_step);
      if (step === null) return false;
      db.run('UPDATE users SET totp_last_step = ? WHERE id = ?', step, row.id);
      return true;
    }
    if (row.two_factor === 'email') {
      try {
        checkCode(row, 'login', digits);
        return true;
      } catch (e) {
        if (e instanceof HttpError && e.code === 'code_expired') throw e;
        return false;
      }
    }
    return false;
  };
  /** Conta pelo nome de usuário ou pelo e-mail. */
  const userByLogin = (login) => {
    const l = login.trim().replace(/^@/, '').toLowerCase();
    return l.includes('@') ? model.userByEmail(l) : model.userByUsername(l);
  };
  const requireServer = (serverId, userId) => {
    const s = model.serverRow(serverId);
    if (!s) throw notFound('Sala não encontrada.');
    const role = model.memberRole(s.id, userId);
    if (!role) throw forbidden('Você não faz parte desta sala.');
    return { server: s, role };
  };
  const requireOwner = (serverId, userId) => {
    const r = requireServer(serverId, userId);
    if (r.role !== 'owner') throw forbidden('Só o dono da sala pode fazer isso.');
    return r;
  };
  const requireChannel = (channelId, userId) => {
    const c = model.channelRow(channelId);
    if (!c || !model.canAccess(userId, c)) throw notFound('Canal não encontrado.');
    return c;
  };
  const pushServer = (serverId, t = 'server.update') => {
    const s = model.serverRow(serverId);
    if (!s) return;
    for (const uid of model.serverMemberIds(serverId)) hub.send(uid, t, model.serializeServer(s, uid));
  };
  const pushUser = (userId) => {
    const u = model.publicUserById(userId);
    hub.sendMany([...model.audienceOf(userId), userId], 'user.update', u);
  };
  const checkAttachments = async (list) => {
    if (list === undefined || list === null) return [];
    if (!Array.isArray(list) || list.length > 10) throw bad('Anexos inválidos.');
    for (const a of list) {
      if (!a || typeof a.url !== 'string' || !UPLOAD_URL_RE.test(a.url)) throw bad('Anexo inválido.');
      if (!(await files.exists(a.url.slice('/uploads/'.length)))) throw bad('Anexo não encontrado.');
    }
    return list.map((a) => {
      return {
        url: a.url,
        name: String(a.name ?? 'arquivo').slice(0, 200),
        type: String(a.type ?? 'application/octet-stream').slice(0, 100),
        size: Number(a.size) || 0,
        width: Number(a.width) || undefined,
        height: Number(a.height) || undefined,
      };
    });
  };

  // ---------------- público ----------------
  router.get('/api/health', () => ({
    ok: true,
    name: 'Papo',
    version: '1.5.0',
    registration: cfg.allowRegistration,
    passwordReset: !!mailer,
    email: !!mailer,
    emailRequired: true,
    twoFactor: true,
    time: Date.now(),
  }), { auth: false });

  router.post('/api/auth/register', async (ctx) => {
    limit(ctx);
    if (!cfg.allowRegistration) throw forbidden('Cadastro desativado neste servidor.');
    const body = await ctx.json();
    const username = str(body.username, 'usuário', { min: 3, max: 32 }).toLowerCase();
    if (!USERNAME_RE.test(username)) throw bad('O usuário deve ter 3 a 32 caracteres: letras minúsculas, números, "_" ou ".".');
    const displayName = str(body.displayName || username, 'nome', { min: 1, max: 32 });
    const password = newPassword(body.password, username);
    const email = emailOrNull(body.email);
    if (!email) throw bad('Coloque o seu e-mail: ele protege a conta e serve para recuperar a senha.', 'email_required');
    if (model.userByUsername(username)) throw new HttpError(409, 'Esse nome de usuário já existe.', 'username_taken');
    if (emailTaken(email, null)) throw new HttpError(409, 'Esse e-mail já está em outra conta.', 'email_taken');
    const id = newId();
    const hash = await bcrypt.hash(password, 10);
    db.run(
      'INSERT INTO users (id, username, display_name, password_hash, accent, created_at, email) VALUES (?, ?, ?, ?, ?, ?, ?)',
      id, username, displayName, hash, randomInt(0, 8), Date.now(), email,
    );
    const row = model.userRow(id);
    const { token, user } = startSession(row, ctx, body);
    return { status: 201, body: { token, user } };
  }, { auth: false });

  router.post('/api/auth/login', async (ctx) => {
    limit(ctx);
    const body = await ctx.json();
    const login = str(body.username, 'usuário', { min: 1, max: 254 });
    const password = str(body.password, 'senha', { min: 1, max: 128, trim: false });
    const row = userByLogin(login);
    if (row && !passwordFailures.allowed(row.id)) throw accountLocked();
    if (!row || !(await bcrypt.compare(password, row.password_hash))) {
      if (row) passwordFailures.check(row.id);
      throw new HttpError(401, 'Usuário ou senha incorretos.', 'bad_credentials');
    }
    passwordFailures.reset(row.id);
    if (row.two_factor) return secondStep(row);
    return finishLogin(row, ctx, body);
  }, { auth: false });

  // Segunda etapa: o código do app autenticador, do e-mail ou um código de recuperação.
  router.post('/api/auth/2fa', async (ctx) => {
    limit(ctx);
    const body = await ctx.json();
    const row = verifyTicket(cfg, model, body.ticket);
    if (!row) throw bad('Demorou demais. Digite a senha de novo.', 'ticket_expired');
    if (!row.two_factor) return finishLogin(row, ctx, body);
    if (!codeFailures.allowed(row.id)) throw accountLocked();
    const code = str(body.code, 'código', { min: 1, max: 20 });
    if (!(await checkSecondFactor(row, code))) {
      codeFailures.check(row.id);
      throw bad('Código incorreto. Confira e tente de novo.', 'bad_code');
    }
    codeFailures.reset(row.id);
    return finishLogin(model.userRow(row.id), ctx, body);
  }, { auth: false });

  // Manda de novo o código por e-mail (verificação em 2 etapas por e-mail).
  router.post('/api/auth/2fa/resend', async (ctx) => {
    limit(ctx);
    const body = await ctx.json();
    const row = verifyTicket(cfg, model, body.ticket);
    if (!row) throw bad('Demorou demais. Digite a senha de novo.', 'ticket_expired');
    if (row.two_factor !== 'email') throw bad('Use o código do app autenticador.');
    await sendCode(row, 'login', row.email, (code) => loginCodeEmail(row.display_name, code));
    return { ok: true, email: maskEmail(row.email) };
  }, { auth: false });

  // Troca a sessão por uma nova (o app chama ao abrir, para nunca precisar entrar de novo).
  // Sessões antigas (de antes da lista de aparelhos) ganham aqui o seu aparelho.
  router.post('/api/auth/refresh', async (ctx) => {
    const { user } = ctx;
    let body = {};
    try {
      body = await ctx.json();
    } catch {}
    let sid = user.session_id;
    if (!sid) sid = model.createSession(user.id, { device: deviceName(body.device), place: ctx.place ?? '' });
    else if (body.device) db.run('UPDATE sessions SET device = ?, place = ? WHERE id = ?', deviceName(body.device), ctx.place || model.sessionRow(sid)?.place || '', sid);
    return { token: signToken(cfg, user, sid), user: selfUser(user) };
  });

  // Sair: desconecta este aparelho.
  router.post('/api/auth/logout', ({ user }) => {
    if (user.session_id) {
      model.deleteSession(user.id, user.session_id);
      hub.kickSessions(user.id, { sessionId: user.session_id });
    }
    return { ok: true };
  });

  // "Esqueci a senha": manda um código de 6 números para o e-mail da conta.
  router.post('/api/auth/forgot', async (ctx) => {
    limit(ctx);
    const body = await ctx.json();
    const login = str(body.login, 'usuário ou e-mail', { min: 1, max: 254 });
    const user = userByLogin(login);
    if (!user) throw notFound('Não achamos nenhuma conta com esse usuário ou e-mail.');
    if (!user.email) {
      throw new HttpError(400, 'Essa conta não tem e-mail cadastrado, então não dá para mandar o código. Peça ajuda para quem cuida do servidor.', 'no_email');
    }
    await sendCode(user, 'reset', user.email, (code) => resetEmail(user.display_name, code));
    return { ok: true, email: maskEmail(user.email) };
  }, { auth: false });

  // Confere o código do e-mail e troca a senha. Desconecta todos os aparelhos e entra neste.
  router.post('/api/auth/reset', async (ctx) => {
    limit(ctx);
    if (!resetLimiter.check(ctx.ip || 'x')) throw new HttpError(429, 'Muitas tentativas. Espere um minuto.', 'rate_limited');
    const body = await ctx.json();
    const login = str(body.login, 'usuário ou e-mail', { min: 1, max: 254 });
    const code = str(body.code, 'código', { min: 1, max: 12 }).replace(/\D/g, '');
    const user = userByLogin(login);
    if (!user) throw bad('Esse código expirou. Peça um novo.', 'code_expired');
    const password = newPassword(body.password, user.username);
    checkCode(user, 'reset', code);
    const hash = await bcrypt.hash(password, 10);
    db.run('UPDATE users SET password_hash = ?, pwd_changed_at = ? WHERE id = ?', hash, Date.now(), user.id);
    // O código chegou no e-mail: ele é mesmo da pessoa.
    if (!user.email_verified_at) db.run('UPDATE users SET email_verified_at = ? WHERE id = ?', Date.now(), user.id);
    model.deleteOtherSessions(user.id, null);
    hub.kickSessions(user.id, { exceptSessionId: '' });
    passwordFailures.reset(user.id);
    const fresh = model.userRow(user.id);
    // Com a verificação em 2 etapas ligada, ainda pede o código para entrar.
    if (fresh.two_factor) return secondStep(fresh);
    const { token, user: me } = startSession(fresh, ctx, body);
    return { token, user: me };
  }, { auth: false });

  // ---------------- conta ----------------
  router.get('/api/me', ({ user }) => selfUser(user));

  router.patch('/api/me', async ({ json, user }) => {
    const body = await json();
    const sets = [];
    const vals = [];
    if ('displayName' in body) {
      sets.push('display_name = ?');
      vals.push(str(body.displayName, 'nome', { min: 1, max: 32 }));
    }
    if ('about' in body) {
      sets.push('about = ?');
      vals.push(str(body.about, 'sobre mim', { max: 190 }));
    }
    if ('avatarUrl' in body) {
      if (body.avatarUrl !== null && !(typeof body.avatarUrl === 'string' && UPLOAD_URL_RE.test(body.avatarUrl))) throw bad('Avatar inválido.');
      sets.push('avatar_url = ?');
      vals.push(body.avatarUrl);
    }
    if ('bannerUrl' in body) {
      if (body.bannerUrl !== null && !(typeof body.bannerUrl === 'string' && UPLOAD_URL_RE.test(body.bannerUrl))) throw bad('Capa inválida.');
      sets.push('banner_url = ?');
      vals.push(body.bannerUrl);
    }
    if ('accent' in body) {
      sets.push('accent = ?');
      vals.push(profileColor(body.accent) ?? 0);
    }
    if ('accent2' in body) {
      sets.push('accent2 = ?');
      vals.push(body.accent2 === null ? null : profileColor(body.accent2));
    }
    if ('statusPref' in body) {
      if (!STATUS_PREFS.includes(body.statusPref)) throw bad('Status inválido.');
      sets.push('status_pref = ?');
      vals.push(body.statusPref);
    }
    if ('loginAlerts' in body) {
      sets.push('login_alerts = ?');
      vals.push(body.loginAlerts ? 1 : 0);
    }
    let passwordOk = false;
    const confirmPassword = async () => {
      if (passwordOk) return;
      await requirePassword(user, body.currentPassword, 'Senha atual incorreta.');
      passwordOk = true;
    };
    if ('email' in body) {
      const email = emailOrNull(body.email);
      if (!email) throw bad('Coloque um e-mail.', 'email_required');
      if (email !== (user.email ?? '').toLowerCase()) {
        // Trocar um e-mail que já existia pede a senha (quem pegou o celular destravado
        // não consegue roubar a conta trocando o e-mail).
        if (user.email) await confirmPassword();
        if (user.two_factor === 'email') {
          throw bad('Desligue a verificação em 2 etapas por e-mail antes de trocar o e-mail.', 'two_factor_email');
        }
        if (emailTaken(email, user.id)) throw new HttpError(409, 'Esse e-mail já está em outra conta.', 'email_taken');
        sets.push('email = ?', 'email_verified_at = ?');
        vals.push(email, null);
      }
    }
    if ('username' in body) {
      const username = str(body.username, 'usuário', { min: 3, max: 32 }).replace(/^@/, '').toLowerCase();
      if (username !== user.username.toLowerCase()) {
        if (!USERNAME_RE.test(username)) throw bad('O usuário deve ter 3 a 32 caracteres: letras minúsculas, números, "_" ou ".".', 'bad_username');
        // Trocar o @ pede a senha (ele também serve para entrar na conta).
        await confirmPassword();
        const taken = model.userByUsername(username);
        if (taken && taken.id !== user.id) throw new HttpError(409, 'Esse nome de usuário já existe.', 'username_taken');
        sets.push('username = ?');
        vals.push(username);
      }
    }
    let passwordChanged = false;
    if ('newPassword' in body) {
      await confirmPassword();
      sets.push('password_hash = ?', 'pwd_changed_at = ?');
      vals.push(await bcrypt.hash(newPassword(body.newPassword, user.username), 10), Date.now());
      passwordChanged = true;
    }
    if (sets.length) db.run(`UPDATE users SET ${sets.join(', ')} WHERE id = ?`, ...vals, user.id);
    let sid = user.session_id;
    if (passwordChanged) {
      // Trocar a senha desconecta os outros aparelhos; este continua (com um token novo).
      model.deleteOtherSessions(user.id, sid);
      hub.kickSessions(user.id, { exceptSessionId: sid });
      if (!sid) sid = model.createSession(user.id, {});
    }
    const row = model.userRow(user.id);
    pushUser(user.id);
    if ('statusPref' in body) hub.broadcastPresence(user.id);
    hub.send(user.id, 'self.update', selfUser(row));
    return passwordChanged ? { ...selfUser(row), token: signToken(cfg, row, sid) } : selfUser(row);
  });

  // ---------------- segurança ----------------
  router.get('/api/me/security', ({ user }) => ({
    email: user.email ?? null,
    emailVerified: !!user.email && !!user.email_verified_at,
    twoFactor: user.two_factor ?? null,
    backupCodesLeft: backupList(user).length,
    loginAlerts: !!user.login_alerts,
    emailConfigured: !!mailer,
  }));

  // Confirmar o e-mail: manda o código...
  router.post('/api/me/email/send-code', async ({ user }) => {
    if (!user.email) throw bad('Cadastre um e-mail primeiro.', 'no_email');
    if (user.email_verified_at) return { ok: true, alreadyVerified: true };
    await sendCode(user, 'verify', user.email, (code) => verifyEmail(user.display_name, code));
    return { ok: true, email: maskEmail(user.email) };
  });

  // ...e confere.
  router.post('/api/me/email/verify', async ({ json, user }) => {
    const body = await json();
    const code = str(body.code, 'código', { min: 1, max: 12 }).replace(/\D/g, '');
    if (!user.email) throw bad('Cadastre um e-mail primeiro.', 'no_email');
    checkCode(user, 'verify', code);
    db.run('UPDATE users SET email_verified_at = ? WHERE id = ?', Date.now(), user.id);
    const row = model.userRow(user.id);
    hub.send(user.id, 'self.update', selfUser(row));
    return selfUser(row);
  });

  // Verificação em 2 etapas com app autenticador: 1) gera o segredo (QR code)...
  router.post('/api/me/2fa/totp/setup', async ({ json, user }) => {
    const body = await json();
    await requirePassword(user, body.password);
    const secret = newTotpSecret();
    db.run('UPDATE users SET totp_pending = ? WHERE id = ?', await sealSecret(cfg, secret), user.id);
    return { secret, uri: totpUri(secret, user.username) };
  });

  // ...2) confere o primeiro código do app e liga.
  router.post('/api/me/2fa/totp/enable', async ({ json, user }) => {
    const body = await json();
    const secret = await openSecret(cfg, user.totp_pending);
    if (!secret) throw bad('Comece de novo a configuração do app autenticador.', 'no_pending');
    const step = verifyTotp(secret, body.code, 0);
    if (step === null) throw bad('Código incorreto. Confira o código que aparece no app e tente de novo.', 'bad_code');
    const codes = newBackupCodes();
    db.run(
      `UPDATE users SET two_factor = 'totp', totp_secret = ?, totp_pending = NULL, totp_last_step = ?, backup_codes = ? WHERE id = ?`,
      await sealSecret(cfg, secret), step, JSON.stringify(codes.map((c) => backupHash(cfg, user.id, c))), user.id,
    );
    return { ...afterSecurityChange(user.id), backupCodes: codes };
  });

  // Verificação em 2 etapas por e-mail (precisa do e-mail confirmado).
  router.post('/api/me/2fa/email/enable', async ({ json, user }) => {
    const body = await json();
    await requirePassword(user, body.password);
    if (!user.email || !user.email_verified_at) throw bad('Confirme o seu e-mail primeiro.', 'email_not_verified');
    if (!mailer) throw new HttpError(503, 'O envio de e-mail ainda não foi configurado neste servidor.', 'email_not_configured');
    const codes = newBackupCodes();
    db.run(
      `UPDATE users SET two_factor = 'email', totp_secret = NULL, totp_pending = NULL, backup_codes = ? WHERE id = ?`,
      JSON.stringify(codes.map((c) => backupHash(cfg, user.id, c))), user.id,
    );
    return { ...afterSecurityChange(user.id), backupCodes: codes };
  });

  router.post('/api/me/2fa/disable', async ({ json, user }) => {
    const body = await json();
    await requirePassword(user, body.password);
    db.run('UPDATE users SET two_factor = NULL, totp_secret = NULL, totp_pending = NULL, backup_codes = NULL WHERE id = ?', user.id);
    return afterSecurityChange(user.id);
  });

  // Novos códigos de recuperação (os antigos param de valer).
  router.post('/api/me/2fa/backup-codes', async ({ json, user }) => {
    const body = await json();
    await requirePassword(user, body.password);
    if (!user.two_factor) throw bad('Ligue a verificação em 2 etapas primeiro.');
    const codes = newBackupCodes();
    db.run('UPDATE users SET backup_codes = ? WHERE id = ?', JSON.stringify(codes.map((c) => backupHash(cfg, user.id, c))), user.id);
    return { backupCodes: codes };
  });

  // Aparelhos conectados.
  router.get('/api/me/sessions', ({ user }) =>
    model.sessionsOf(user.id).map((s) => ({
      id: s.id,
      device: s.device,
      place: s.place,
      createdAt: s.created_at,
      lastSeenAt: s.last_seen_at,
      current: s.id === user.session_id,
      online: hub.sessionOnline?.(user.id, s.id) ?? false,
    })),
  );

  router.delete('/api/me/sessions/:id', ({ params, user }) => {
    if (params.id === user.session_id) throw bad('Para desconectar este aparelho, use "Sair".');
    const r = model.deleteSession(user.id, params.id);
    if (!r?.changes) throw notFound('Aparelho não encontrado.');
    hub.kickSessions(user.id, { sessionId: params.id });
    return { ok: true };
  });

  router.post('/api/me/sessions/logout-others', ({ user }) => {
    // Quem ainda usa um token antigo (sem aparelho) ganha o seu agora, para não cair junto.
    const sid = user.session_id ?? model.createSession(user.id, {});
    model.deleteOtherSessions(user.id, sid);
    hub.kickSessions(user.id, { exceptSessionId: sid });
    return { ok: true, token: signToken(cfg, model.userRow(user.id), sid) };
  });

  router.get('/api/users/:id', ({ params }) => {
    const u = model.publicUserById(params.id);
    if (!u) throw notFound('Usuário não encontrado.');
    return u;
  });

  // ---------------- amigos ----------------
  router.get('/api/friends', ({ user }) => model.friendsOf(user.id));

  router.post('/api/friends', async ({ json, user }) => {
    const body = await json();
    const username = str(body.username, 'usuário', { min: 1, max: 64 }).replace(/^@/, '').toLowerCase();
    const other = model.userByUsername(username);
    if (!other) throw notFound('Não achamos ninguém com esse usuário. Confira se digitou certinho.');
    if (other.id === user.id) throw bad('Você não pode adicionar a si mesmo. 🙂');
    const f = model.friendship(user.id, other.id);
    if (f?.status === 'accepted') throw new HttpError(409, 'Vocês já são amigos!', 'already_friends');
    if (f && f.requester_id === user.id) throw new HttpError(409, 'Pedido já enviado. Aguarde a resposta.', 'already_requested');
    if (f && f.requester_id === other.id) {
      // A outra pessoa já tinha pedido: aceita direto.
      db.run("UPDATE friendships SET status = 'accepted' WHERE requester_id = ? AND addressee_id = ?", other.id, user.id);
      hub.send(user.id, 'friend.update', { user: publicUser(other), status: 'accepted' });
      hub.send(other.id, 'friend.update', { user: publicUser(user), status: 'accepted' });
      hub.send(user.id, 'presence', { userId: other.id, status: hub.presenceOf(other.id) });
      hub.send(other.id, 'presence', { userId: user.id, status: hub.presenceOf(user.id) });
      return { user: publicUser(other), status: 'accepted' };
    }
    db.run("INSERT INTO friendships (requester_id, addressee_id, status, created_at) VALUES (?, ?, 'pending', ?)", user.id, other.id, Date.now());
    hub.send(other.id, 'friend.update', { user: publicUser(user), status: 'incoming' });
    hub.send(user.id, 'friend.update', { user: publicUser(other), status: 'outgoing' });
    return { status: 201, body: { user: publicUser(other), status: 'outgoing' } };
  });

  router.post('/api/friends/:id/accept', ({ params, user }) => {
    const f = model.friendship(user.id, params.id);
    if (!f || f.status !== 'pending' || f.addressee_id !== user.id) throw notFound('Pedido de amizade não encontrado.');
    db.run("UPDATE friendships SET status = 'accepted' WHERE requester_id = ? AND addressee_id = ?", params.id, user.id);
    const other = model.userRow(params.id);
    hub.send(user.id, 'friend.update', { user: publicUser(other), status: 'accepted' });
    hub.send(other.id, 'friend.update', { user: publicUser(user), status: 'accepted' });
    hub.send(user.id, 'presence', { userId: other.id, status: hub.presenceOf(other.id) });
    hub.send(other.id, 'presence', { userId: user.id, status: hub.presenceOf(user.id) });
    return { user: publicUser(other), status: 'accepted' };
  });

  router.delete('/api/friends/:id', ({ params, user }) => {
    const r = db.run(
      'DELETE FROM friendships WHERE (requester_id = ? AND addressee_id = ?) OR (requester_id = ? AND addressee_id = ?)',
      user.id, params.id, params.id, user.id,
    );
    if (!r.changes) throw notFound('Amizade não encontrada.');
    hub.send(user.id, 'friend.remove', { userId: params.id });
    hub.send(params.id, 'friend.remove', { userId: user.id });
    return { ok: true };
  });

  // ---------------- conversas privadas ----------------
  router.get('/api/dms', ({ user }) => model.dmsOf(user.id));

  router.post('/api/dms', async ({ json, user }) => {
    const body = await json();
    const otherId = str(body.userId, 'userId', { min: 1, max: 64 });
    if (otherId === user.id) throw bad('Conversa inválida.');
    if (!model.userRow(otherId)) throw notFound('Usuário não encontrado.');
    const existing = db.get('SELECT id FROM channels WHERE dm_key = ?', [user.id, otherId].sort().join(':'));
    // Só amigos podem iniciar conversas novas.
    if (!existing && !model.areFriends(user.id, otherId)) throw forbidden('Vocês precisam ser amigos para conversar no privado.');
    const { channel, created } = model.getOrCreateDm(user.id, otherId);
    if (created) {
      hub.send(user.id, 'dm.create', model.serializeDm(channel, user.id));
      hub.send(otherId, 'dm.create', model.serializeDm(channel, otherId));
    }
    return model.serializeDm(channel, user.id);
  });

  // ---------------- salas ----------------
  router.get('/api/servers', ({ user }) => model.serversOf(user.id));

  router.post('/api/servers', async ({ json, user }) => {
    const body = await json();
    const name = str(body.name, 'nome da sala', { min: 1, max: 60 });
    const id = model.createServer(user.id, name);
    if (body.iconUrl && UPLOAD_URL_RE.test(body.iconUrl)) db.run('UPDATE servers SET icon_url = ? WHERE id = ?', body.iconUrl, id);
    const s = model.serializeServer(model.serverRow(id), user.id);
    hub.send(user.id, 'server.create', s);
    return { status: 201, body: s };
  });

  router.get('/api/servers/:id', ({ params, user }) => {
    const { server } = requireServer(params.id, user.id);
    return model.serializeServer(server, user.id);
  });

  router.patch('/api/servers/:id', async ({ json, params, user }) => {
    requireOwner(params.id, user.id);
    const body = await json();
    if ('name' in body) db.run('UPDATE servers SET name = ? WHERE id = ?', str(body.name, 'nome da sala', { min: 1, max: 60 }), params.id);
    if ('iconUrl' in body) {
      if (body.iconUrl !== null && !(typeof body.iconUrl === 'string' && UPLOAD_URL_RE.test(body.iconUrl))) throw bad('Ícone inválido.');
      db.run('UPDATE servers SET icon_url = ? WHERE id = ?', body.iconUrl, params.id);
    }
    pushServer(params.id);
    return model.serializeServer(model.serverRow(params.id), user.id);
  });

  router.delete('/api/servers/:id', ({ params, user }) => {
    requireOwner(params.id, user.id);
    const members = model.serverMemberIds(params.id);
    for (const c of db.all("SELECT id FROM channels WHERE server_id = ? AND type = 'voice'", params.id)) hub.dropChannel(c.id);
    db.run('DELETE FROM servers WHERE id = ?', params.id);
    hub.sendMany(members, 'server.delete', { id: params.id });
    return { ok: true };
  });

  router.post('/api/servers/:id/invite', ({ params, user }) => {
    requireOwner(params.id, user.id);
    db.run('UPDATE servers SET invite_code = ? WHERE id = ?', newInviteCode(), params.id);
    pushServer(params.id);
    return { inviteCode: model.serverRow(params.id).invite_code };
  });

  router.post('/api/servers/join', async ({ json, user }) => {
    const body = await json();
    let code = str(body.inviteCode, 'código de convite', { min: 1, max: 200 });
    code = code.split('/').pop().trim();
    const s = db.get('SELECT * FROM servers WHERE invite_code = ?', code);
    if (!s) throw notFound('Convite inválido ou expirado.');
    if (!model.memberRole(s.id, user.id)) {
      db.run("INSERT INTO server_members (server_id, user_id, role, joined_at) VALUES (?, ?, 'member', ?)", s.id, user.id, Date.now());
      const member = { user: publicUser(user), role: 'member', joinedAt: Date.now() };
      hub.sendMany(model.serverMemberIds(s.id), 'server.member.add', { serverId: s.id, member }, user.id);
      // Os outros membros passam a ver a presença do novo membro e vice-versa.
      const members = model.serverMemberIds(s.id).filter((id) => id !== user.id);
      hub.sendMany(members, 'presence', { userId: user.id, status: hub.presenceOf(user.id) });
      for (const id of members) hub.send(user.id, 'presence', { userId: id, status: hub.presenceOf(id) });
      const full = model.serializeServer(s, user.id);
      hub.send(user.id, 'server.create', full);
      // Estados de voz da sala recém-entrada.
      for (const st of hub.visibleVoiceStates(user.id)) if (st.serverId === s.id) hub.send(user.id, 'voice.state', st);
      return full;
    }
    return model.serializeServer(s, user.id);
  });

  router.post('/api/servers/:id/leave', ({ params, user }) => {
    const { role } = requireServer(params.id, user.id);
    if (role === 'owner') throw bad('O dono não pode sair. Apague a sala ou continue nela.');
    const v = hub.voice.get(user.id);
    if (v?.serverId === params.id) hub.leaveVoice(user.id);
    db.run('DELETE FROM server_members WHERE server_id = ? AND user_id = ?', params.id, user.id);
    hub.sendMany(model.serverMemberIds(params.id), 'server.member.remove', { serverId: params.id, userId: user.id });
    hub.send(user.id, 'server.delete', { id: params.id });
    return { ok: true };
  });

  router.delete('/api/servers/:id/members/:userId', ({ params, user }) => {
    requireOwner(params.id, user.id);
    if (params.userId === user.id) throw bad('Você não pode se expulsar.');
    const v = hub.voice.get(params.userId);
    if (v?.serverId === params.id) hub.leaveVoice(params.userId);
    const r = db.run('DELETE FROM server_members WHERE server_id = ? AND user_id = ?', params.id, params.userId);
    if (!r.changes) throw notFound('Membro não encontrado.');
    hub.sendMany(model.serverMemberIds(params.id), 'server.member.remove', { serverId: params.id, userId: params.userId });
    hub.send(params.userId, 'server.delete', { id: params.id });
    return { ok: true };
  });

  // ---------------- canais ----------------
  router.post('/api/servers/:id/channels', async ({ json, params, user }) => {
    requireOwner(params.id, user.id);
    const body = await json();
    const type = body.type === 'voice' ? 'voice' : 'text';
    let name = str(body.name, 'nome do canal', { min: 1, max: 50 });
    if (type === 'text') name = name.toLowerCase().replace(/\s+/g, '-');
    const pos = (db.get('SELECT MAX(position) AS p FROM channels WHERE server_id = ?', params.id)?.p ?? 0) + 1;
    const id = newId();
    db.run('INSERT INTO channels (id, server_id, type, name, position, created_at) VALUES (?, ?, ?, ?, ?, ?)', id, params.id, type, name, pos, Date.now());
    const c = model.channelRow(id);
    for (const uid of model.serverMemberIds(params.id)) hub.send(uid, 'channel.create', model.serializeChannel(c, uid));
    return { status: 201, body: model.serializeChannel(c, user.id) };
  });

  router.patch('/api/channels/:id', async ({ json, params, user }) => {
    const c = model.channelRow(params.id);
    if (!c || c.type === 'dm') throw notFound('Canal não encontrado.');
    requireOwner(c.server_id, user.id);
    const body = await json();
    if ('name' in body) {
      let name = str(body.name, 'nome do canal', { min: 1, max: 50 });
      if (c.type === 'text') name = name.toLowerCase().replace(/\s+/g, '-');
      db.run('UPDATE channels SET name = ? WHERE id = ?', name, c.id);
    }
    if ('topic' in body) db.run('UPDATE channels SET topic = ? WHERE id = ?', str(body.topic, 'tópico', { max: 300 }), c.id);
    const updated = model.channelRow(c.id);
    for (const uid of model.serverMemberIds(c.server_id)) hub.send(uid, 'channel.update', model.serializeChannel(updated, uid));
    return model.serializeChannel(updated, user.id);
  });

  router.delete('/api/channels/:id', ({ params, user }) => {
    const c = model.channelRow(params.id);
    if (!c || c.type === 'dm') throw notFound('Canal não encontrado.');
    requireOwner(c.server_id, user.id);
    const count = db.get('SELECT COUNT(*) AS n FROM channels WHERE server_id = ?', c.server_id).n;
    if (count <= 1) throw bad('A sala precisa ter pelo menos um canal.');
    hub.dropChannel(c.id);
    db.run('DELETE FROM channels WHERE id = ?', c.id);
    hub.sendMany(model.serverMemberIds(c.server_id), 'channel.delete', { id: c.id, serverId: c.server_id });
    return { ok: true };
  });

  router.post('/api/channels/:id/read', async ({ json, params, user }) => {
    const c = requireChannel(params.id, user.id);
    const body = await json();
    const last = body.messageId ? String(body.messageId) : model.lastMessageId(c.id);
    if (last) model.markRead(user.id, c.id, last);
    return { ok: true, lastReadId: model.lastReadId(user.id, c.id) };
  });

  // ---------------- mensagens ----------------
  router.get('/api/channels/:id/messages', ({ params, user, query }) => {
    const c = requireChannel(params.id, user.id);
    if (c.type === 'voice') return [];
    const limitN = Math.max(1, Math.min(100, Number(query.get('limit')) || 50));
    return model.listMessages(c.id, { before: query.get('before'), after: query.get('after'), limit: limitN });
  });

  router.post('/api/channels/:id/messages', async ({ json, params, user }) => {
    const c = requireChannel(params.id, user.id);
    if (c.type === 'voice') throw bad('Canais de voz não têm chat.');
    if (c.type === 'dm') {
      const otherId = model.dmMemberIds(c.id).find((id) => id !== user.id);
      if (otherId && !model.areFriends(user.id, otherId)) throw forbidden('Vocês precisam ser amigos para conversar no privado.');
    }
    const body = await json();
    const content = str(body.content, 'mensagem', { max: 4000, trim: false }).replace(/^\s+$/, '');
    const attachments = await checkAttachments(body.attachments);
    if (!content.trim() && !attachments.length) throw bad('A mensagem está vazia.');
    let replyTo = null;
    if (body.replyTo) {
      const r = db.get('SELECT id FROM messages WHERE id = ? AND channel_id = ?', String(body.replyTo), c.id);
      replyTo = r?.id ?? null;
    }
    const msg = model.createMessage({ channelId: c.id, authorId: user.id, content, attachments, replyTo });
    if (body.nonce) msg.nonce = String(body.nonce).slice(0, 64);
    hub.sendMany(model.channelAudience(c), 'message.create', msg);
    return { status: 201, body: msg };
  });

  router.patch('/api/messages/:id', async ({ json, params, user }) => {
    const m = db.get('SELECT * FROM messages WHERE id = ?', params.id);
    if (!m) throw notFound('Mensagem não encontrada.');
    if (m.author_id !== user.id) throw forbidden('Você só pode editar suas mensagens.');
    const body = await json();
    const content = str(body.content, 'mensagem', { min: 1, max: 4000, trim: false });
    db.run('UPDATE messages SET content = ?, edited_at = ? WHERE id = ?', content, Date.now(), m.id);
    const msg = model.messageById(m.id);
    hub.sendMany(model.channelAudience(model.channelRow(m.channel_id)), 'message.update', msg);
    return msg;
  });

  router.delete('/api/messages/:id', ({ params, user }) => {
    const m = db.get('SELECT * FROM messages WHERE id = ?', params.id);
    if (!m) throw notFound('Mensagem não encontrada.');
    const c = model.channelRow(m.channel_id);
    const isOwner = c.server_id && model.memberRole(c.server_id, user.id) === 'owner';
    if (m.author_id !== user.id && !isOwner) throw forbidden('Você não pode apagar esta mensagem.');
    db.run('DELETE FROM messages WHERE id = ?', m.id);
    hub.sendMany(model.channelAudience(c), 'message.delete', { id: m.id, channelId: c.id });
    return { ok: true };
  });

  // ---------------- uploads ----------------
  router.post('/api/uploads', async (ctx) => {
    const type = String(ctx.header('content-type') ?? '').split(';')[0].trim().toLowerCase();
    let name = 'arquivo';
    try {
      name = decodeURIComponent(String(ctx.header('x-filename') ?? 'arquivo')).slice(0, 200);
    } catch {}
    const ext = UPLOAD_TYPES[type] ?? (extOf(name) || 'bin');
    const file = `${randomHex(16)}.${ext}`;
    const size = await files.save(file, ctx);
    if (!size) throw bad('Arquivo vazio.');
    return { status: 201, body: { url: `/uploads/${file}`, name, type: type || 'application/octet-stream', size } };
  }, { raw: true });

  // ---------------- chamadas (LiveKit) ----------------
  router.post('/api/voice/token', async (ctx) => {
    const { user } = ctx;
    if (!cfg.livekit.apiKey || !cfg.livekit.apiSecret) throw new HttpError(503, 'As chamadas ainda não foram configuradas neste servidor.', 'voice_not_configured');
    const body = await ctx.json();
    const c = requireChannel(String(body.channelId ?? ''), user.id);
    if (c.type === 'text') throw bad('Este canal não tem chamada.');
    if (c.type === 'dm') {
      const otherId = model.dmMemberIds(c.id).find((id) => id !== user.id);
      if (otherId && !model.areFriends(user.id, otherId)) throw forbidden('Vocês precisam ser amigos para ligar.');
    }
    const token = await createVoiceToken(cfg, { user, room: c.id });
    return { url: publicLivekitUrl(cfg, ctx.origin), token, room: c.id };
  });
}
