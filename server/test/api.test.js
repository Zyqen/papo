import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import net from 'node:net';
import WebSocket from 'ws';
import { loadConfig } from '../src/config.js';
import { createApp, makeLogger } from '../src/app.js';
import { totpCode, TOTP_STEP_S } from '../src/security.js';
import { signToken } from '../src/token.js';

// PAPO_TEST_URL=http://127.0.0.1:8787 roda os mesmos testes num servidor já ligado
// (ex.: a versão Cloudflare com "wrangler dev"), em vez de abrir um servidor Node aqui.
const external = process.env.PAPO_TEST_URL;
let app;
let base;
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'papo-test-'));

// Servidor de e-mail de mentira: guarda as mensagens para o teste ler o código.
// Com PAPO_TEST_URL, o servidor testado precisa de SMTP_HOST=127.0.0.1,
// SMTP_PORT=PAPO_TEST_SMTP_PORT, SMTP_SECURE=false, SMTP_USER e SMTP_PASS quaisquer.
const mails = [];
let smtp;
function startFakeSmtp(port) {
  smtp = net.createServer((sock) => {
    let buf = '';
    let data = null;
    const say = (l) => sock.write(`${l}\r\n`);
    say('220 fake.smtp pronto');
    sock.on('data', (chunk) => {
      buf += chunk.toString('utf8');
      let i;
      while ((i = buf.indexOf('\r\n')) >= 0) {
        const line = buf.slice(0, i);
        buf = buf.slice(i + 2);
        if (data !== null) {
          if (line === '.') {
            mails.push(data.join('\r\n'));
            data = null;
            say('250 guardado');
          } else data.push(line);
          continue;
        }
        const verb = line.split(' ')[0].toUpperCase();
        if (verb === 'EHLO') {
          say('250-fake.smtp');
          say('250 AUTH PLAIN');
        } else if (verb === 'AUTH') say('235 ok');
        else if (verb === 'MAIL' || verb === 'RCPT') say('250 ok');
        else if (verb === 'DATA') {
          data = [];
          say('354 pode mandar');
        } else if (verb === 'QUIT') {
          say('221 tchau');
          sock.end();
        } else say('500 ?');
      }
    });
    sock.on('error', () => {});
  });
  return new Promise((resolve) => smtp.listen(port, '127.0.0.1', () => resolve(smtp.address().port)));
}

/** Corpo de um e-mail (base64) em texto. */
function mailText(raw) {
  const body = raw.split('\r\n\r\n').slice(1).join('').replace(/\r\n/g, '');
  return Buffer.from(body, 'base64').toString('utf8');
}

/** Último código de 6 números mandado para [to] num e-mail que tem o texto [hint]. */
function lastCode(to, hint) {
  for (let i = mails.length - 1; i >= 0; i--) {
    if (!mails[i].includes(`To: <${to}>`)) continue;
    const text = mailText(mails[i]);
    if (!text.includes(hint)) continue;
    const m = text.match(/\b(\d{6})\b/);
    if (m) return m[1];
  }
  return null;
}

const waitMs = (ms) => new Promise((r) => setTimeout(r, ms));
const nowStep = () => Math.floor(Date.now() / 1000 / TOTP_STEP_S);

before(async () => {
  if (external) {
    base = external.replace(/\/$/, '');
    if (process.env.PAPO_TEST_SMTP_PORT) await startFakeSmtp(Number(process.env.PAPO_TEST_SMTP_PORT));
    return;
  }
  const smtpPort = await startFakeSmtp(0);
  const cfg = loadConfig({
    dataDir: tmp,
    port: 0,
    embeddedLivekit: false,
    extra: { authPerMinute: 1000, mail: { host: '127.0.0.1', port: smtpPort, secure: false, user: 'papo@exemplo.com', pass: 'x', from: 'papo@exemplo.com', fromName: 'Papo' } },
  });
  app = createApp(cfg, { log: makeLogger('silent') });
  const addr = await app.listen();
  base = `http://127.0.0.1:${addr.port}`;
});

after(async () => {
  smtp?.close();
  if (external) return;
  await app.close();
  fs.rmSync(tmp, { recursive: true, force: true });
});

async function api(method, p, { token, body, headers = {}, raw } = {}) {
  const res = await fetch(base + p, {
    method,
    headers: {
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...(body !== undefined && !raw ? { 'Content-Type': 'application/json' } : {}),
      ...headers,
    },
    body: raw ?? (body !== undefined ? JSON.stringify(body) : undefined),
  });
  const text = await res.text();
  let data;
  try {
    data = text ? JSON.parse(text) : null;
  } catch {
    data = text;
  }
  return { status: res.status, data };
}

/** Cliente WebSocket que guarda os eventos recebidos. */
function connectWs(token) {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(`${base.replace('http', 'ws')}/ws?token=${token}`);
    const events = [];
    const waiters = [];
    ws.on('message', (raw) => {
      const ev = JSON.parse(raw.toString());
      events.push(ev);
      for (const w of [...waiters]) {
        if (w.pred(ev)) {
          waiters.splice(waiters.indexOf(w), 1);
          w.resolve(ev);
        }
      }
    });
    ws.on('error', reject);
    const client = {
      ws,
      events,
      send: (t, d) => ws.send(JSON.stringify({ t, d })),
      waitFor(t, pred = () => true, timeout = 3000) {
        const found = events.find((e) => e.t === t && pred(e.d));
        if (found) {
          events.splice(events.indexOf(found), 1);
          return Promise.resolve(found.d);
        }
        return new Promise((res, rej) => {
          const w = {
            pred: (e) => e.t === t && pred(e.d),
            resolve: (e) => {
              clearTimeout(timer);
              events.splice(events.indexOf(e), 1);
              res(e.d);
            },
          };
          const timer = setTimeout(() => {
            waiters.splice(waiters.indexOf(w), 1);
            rej(new Error(`timeout esperando ${t}`));
          }, timeout);
          waiters.push(w);
        });
      },
      close: () => ws.close(),
    };
    client.waitFor('ready').then((ready) => resolve({ ...client, ready }), reject);
  });
}

const state = {};

test('health', async () => {
  const r = await api('GET', '/api/health');
  assert.equal(r.status, 200);
  assert.equal(r.data.name, 'Papo');
});

test('cadastro e login', async () => {
  // Sem e-mail não dá; senha fácil demais também não.
  let r = await api('POST', '/api/auth/register', { body: { username: 'Ana', displayName: 'Ana Souza', password: 'girassol42' } });
  assert.equal(r.status, 400);
  assert.equal(r.data.error.code, 'email_required');
  r = await api('POST', '/api/auth/register', { body: { username: 'Ana', password: 'senha123', email: 'ana@exemplo.com' } });
  assert.equal(r.data.error.code, 'weak_password');
  r = await api('POST', '/api/auth/register', { body: { username: 'Ana', password: 'ana12345', email: 'ana@exemplo.com' } });
  assert.equal(r.data.error.code, 'weak_password', 'senha com o nome de usuário');

  r = await api('POST', '/api/auth/register', { body: { username: 'Ana', displayName: 'Ana Souza', password: 'girassol42', email: 'ana.old@exemplo.com', device: 'Teste · Node' } });
  assert.equal(r.status, 201, JSON.stringify(r.data));
  assert.equal(r.data.user.emailVerified, false);
  assert.equal(r.data.user.twoFactor, null);
  assert.equal(r.data.user.username, 'ana');
  state.ana = r.data;

  r = await api('POST', '/api/auth/register', { body: { username: 'bruno', displayName: 'Bruno', password: 'senha456', email: 'bruno@exemplo.com' } });
  assert.equal(r.status, 201);
  state.bruno = r.data;

  r = await api('POST', '/api/auth/register', { body: { username: 'carla', password: 'senha789', email: 'carla@exemplo.com' } });
  assert.equal(r.status, 201);
  assert.equal(r.data.user.displayName, 'carla');
  state.carla = r.data;

  r = await api('POST', '/api/auth/register', { body: { username: 'ana', password: 'outra123', email: 'outra@exemplo.com' } });
  assert.equal(r.status, 409);

  r = await api('POST', '/api/auth/register', { body: { username: 'a b', password: 'outra123', email: 'outra@exemplo.com' } });
  assert.equal(r.status, 400);

  r = await api('POST', '/api/auth/register', { body: { username: 'dudu', password: '123', email: 'outra@exemplo.com' } });
  assert.equal(r.status, 400);

  r = await api('POST', '/api/auth/login', { body: { username: 'ANA', password: 'girassol42' } });
  assert.equal(r.status, 200);
  assert.ok(r.data.token);

  r = await api('POST', '/api/auth/login', { body: { username: 'ana', password: 'errada' } });
  assert.equal(r.status, 401);

  r = await api('GET', '/api/me', { token: state.ana.token });
  assert.equal(r.data.displayName, 'Ana Souza');

  r = await api('GET', '/api/me');
  assert.equal(r.status, 401);
  r = await api('GET', '/api/me', { token: 'lixo' });
  assert.equal(r.status, 401);
});

test('amizade com eventos em tempo real e presença', async () => {
  const wsAna = await connectWs(state.ana.token);
  const wsBruno = await connectWs(state.bruno.token);
  state.wsAna = wsAna;
  state.wsBruno = wsBruno;

  let r = await api('POST', '/api/friends', { token: state.ana.token, body: { username: '@Bruno' } });
  assert.equal(r.status, 201, JSON.stringify(r.data));
  assert.equal(r.data.status, 'outgoing');
  const ev = await wsBruno.waitFor('friend.update');
  assert.equal(ev.status, 'incoming');
  assert.equal(ev.user.username, 'ana');

  r = await api('POST', '/api/friends', { token: state.ana.token, body: { username: 'bruno' } });
  assert.equal(r.status, 409);
  r = await api('POST', '/api/friends', { token: state.ana.token, body: { username: 'ninguem' } });
  assert.equal(r.status, 404);
  r = await api('POST', '/api/friends', { token: state.ana.token, body: { username: 'ana' } });
  assert.equal(r.status, 400);

  // DM só entre amigos
  r = await api('POST', '/api/dms', { token: state.ana.token, body: { userId: state.bruno.user.id } });
  assert.equal(r.status, 403);

  r = await api('POST', `/api/friends/${state.ana.user.id}/accept`, { token: state.bruno.token });
  assert.equal(r.status, 200);
  const acc = await wsAna.waitFor('friend.update', (d) => d.status === 'accepted');
  assert.equal(acc.user.username, 'bruno');
  const pres = await wsAna.waitFor('presence', (d) => d.userId === state.bruno.user.id);
  assert.equal(pres.status, 'online');

  r = await api('GET', '/api/friends', { token: state.ana.token });
  assert.equal(r.data.length, 1);
  assert.equal(r.data[0].status, 'accepted');

  // carla pede, ana pede de volta -> aceito automaticamente
  await api('POST', '/api/friends', { token: state.carla.token, body: { username: 'ana' } });
  r = await api('POST', '/api/friends', { token: state.ana.token, body: { username: 'carla' } });
  assert.equal(r.data.status, 'accepted');
  // e desfaz
  r = await api('DELETE', `/api/friends/${state.carla.user.id}`, { token: state.ana.token });
  assert.equal(r.status, 200);
  await wsAna.waitFor('friend.remove', (d) => d.userId === state.carla.user.id);
});

test('conversa privada, mensagens, digitação, edição e leitura', async () => {
  let r = await api('POST', '/api/dms', { token: state.ana.token, body: { userId: state.bruno.user.id } });
  assert.equal(r.status, 200, JSON.stringify(r.data));
  const dm = r.data;
  assert.equal(dm.recipient.username, 'bruno');
  state.dm = dm;
  await state.wsBruno.waitFor('dm.create');

  const r2 = await api('POST', '/api/dms', { token: state.bruno.token, body: { userId: state.ana.user.id } });
  assert.equal(r2.data.id, dm.id, 'mesma conversa para os dois');

  state.wsAna.send('typing', { channelId: dm.id });
  const typing = await state.wsBruno.waitFor('typing');
  assert.equal(typing.userId, state.ana.user.id);

  r = await api('POST', `/api/channels/${dm.id}/messages`, { token: state.ana.token, body: { content: 'Oi Bruno! 👋', nonce: 'n1' } });
  assert.equal(r.status, 201);
  assert.equal(r.data.nonce, 'n1');
  const m1 = r.data;
  const live = await state.wsBruno.waitFor('message.create', (d) => d.id === m1.id);
  assert.equal(live.content, 'Oi Bruno! 👋');
  assert.equal(live.author.displayName, 'Ana Souza');

  r = await api('POST', `/api/channels/${dm.id}/messages`, { token: state.bruno.token, body: { content: 'E aí!', replyTo: m1.id } });
  assert.equal(r.data.replyTo.id, m1.id);
  assert.equal(r.data.replyTo.author.username, 'ana');

  for (let i = 0; i < 5; i++) await api('POST', `/api/channels/${dm.id}/messages`, { token: state.ana.token, body: { content: `msg ${i}` } });

  r = await api('GET', `/api/channels/${dm.id}/messages?limit=3`, { token: state.bruno.token });
  assert.deepEqual(r.data.map((m) => m.content), ['msg 2', 'msg 3', 'msg 4']);
  r = await api('GET', `/api/channels/${dm.id}/messages?limit=50&before=${r.data[0].id}`, { token: state.bruno.token });
  assert.deepEqual(r.data.map((m) => m.content), ['Oi Bruno! 👋', 'E aí!', 'msg 0', 'msg 1']);

  // carla não vê a conversa
  r = await api('GET', `/api/channels/${dm.id}/messages`, { token: state.carla.token });
  assert.equal(r.status, 404);

  // edição
  r = await api('PATCH', `/api/messages/${m1.id}`, { token: state.ana.token, body: { content: 'Oi Bruno!! (editado)' } });
  assert.ok(r.data.editedAt);
  await state.wsBruno.waitFor('message.update', (d) => d.id === m1.id);
  r = await api('PATCH', `/api/messages/${m1.id}`, { token: state.bruno.token, body: { content: 'hack' } });
  assert.equal(r.status, 403);

  // não lidas
  r = await api('GET', '/api/dms', { token: state.bruno.token });
  const dmB = r.data.find((d) => d.id === dm.id);
  assert.ok(dmB.lastMessageId > (dmB.lastReadId ?? ''));
  const readRes = await api('POST', `/api/channels/${dm.id}/read`, { token: state.bruno.token, body: {} });
  assert.equal(readRes.status, 200, JSON.stringify(readRes.data));
  r = await api('GET', '/api/dms', { token: state.bruno.token });
  assert.equal(r.data.find((d) => d.id === dm.id).lastReadId, dmB.lastMessageId);

  // apagar
  r = await api('DELETE', `/api/messages/${m1.id}`, { token: state.ana.token });
  assert.equal(r.status, 200);
  await state.wsBruno.waitFor('message.delete', (d) => d.id === m1.id);
  r = await api('POST', `/api/channels/${dm.id}/messages`, { token: state.ana.token, body: { content: '   ' } });
  assert.equal(r.status, 400);
});

test('uploads e anexos', async () => {
  const png = Buffer.from('89504e470d0a1a0a0000000d4948445200000001000000010806000000', 'hex');
  let r = await api('POST', '/api/uploads', {
    token: state.ana.token,
    raw: png,
    headers: { 'Content-Type': 'image/png', 'X-Filename': encodeURIComponent('foto legal.png') },
  });
  assert.equal(r.status, 201, JSON.stringify(r.data));
  assert.match(r.data.url, /^\/uploads\/[a-f0-9]+\.png$/);
  assert.equal(r.data.name, 'foto legal.png');
  const up = r.data;

  const res = await fetch(base + up.url);
  assert.equal(res.status, 200);
  assert.equal(res.headers.get('content-type'), 'image/png');
  assert.equal(Buffer.from(await res.arrayBuffer()).length, png.length);

  const ranged = await fetch(base + up.url, { headers: { Range: 'bytes=0-3' } });
  assert.equal(ranged.status, 206);
  assert.equal(Buffer.from(await ranged.arrayBuffer()).length, 4);

  // arquivo maior (vários pedaços de 1 MB na versão Cloudflare), inteiro e por partes
  const big = Buffer.alloc(2_500_000);
  for (let i = 0; i < big.length; i++) big[i] = (i * 7 + (i >> 9)) & 255;
  r = await api('POST', '/api/uploads', { token: state.ana.token, raw: big, headers: { 'Content-Type': 'video/mp4', 'X-Filename': 'video.mp4' } });
  assert.equal(r.status, 201, JSON.stringify(r.data));
  assert.equal(r.data.size, big.length);
  const bigRes = await fetch(base + r.data.url);
  assert.equal(bigRes.headers.get('content-length'), String(big.length));
  assert.ok(Buffer.from(await bigRes.arrayBuffer()).equals(big));
  const mid = await fetch(base + r.data.url, { headers: { Range: 'bytes=1048570-2097160' } });
  assert.equal(mid.status, 206);
  assert.equal(mid.headers.get('content-range'), `bytes 1048570-2097160/${big.length}`);
  assert.ok(Buffer.from(await mid.arrayBuffer()).equals(big.subarray(1048570, 2097161)));
  const tail = await fetch(base + r.data.url, { headers: { Range: 'bytes=-10' } });
  assert.ok(Buffer.from(await tail.arrayBuffer()).equals(big.subarray(big.length - 10)));

  // upload html é servido como download, nunca como página
  r = await api('POST', '/api/uploads', { token: state.ana.token, raw: Buffer.from('<script>alert(1)</script>'), headers: { 'Content-Type': 'text/html', 'X-Filename': 'x.html' } });
  const htmlRes = await fetch(base + r.data.url);
  assert.equal(htmlRes.headers.get('content-type'), 'application/octet-stream');
  assert.equal(htmlRes.headers.get('content-disposition'), 'attachment');

  r = await api('POST', `/api/channels/${state.dm.id}/messages`, {
    token: state.ana.token,
    body: { content: '', attachments: [{ ...up, width: 1, height: 1 }] },
  });
  assert.equal(r.status, 201, JSON.stringify(r.data));
  assert.equal(r.data.attachments[0].url, up.url);

  r = await api('POST', `/api/channels/${state.dm.id}/messages`, {
    token: state.ana.token,
    body: { content: 'x', attachments: [{ url: '/uploads/naoexiste.png' }] },
  });
  assert.equal(r.status, 400);

  r = await api('PATCH', '/api/me', { token: state.ana.token, body: { avatarUrl: up.url, about: 'Oi!', accent: 3 } });
  assert.equal(r.data.avatarUrl, up.url);
  const upd = await state.wsBruno.waitFor('user.update', (d) => d.id === state.ana.user.id);
  assert.equal(upd.avatarUrl, up.url);

  r = await api('POST', '/api/uploads', { token: state.ana.token, raw: Buffer.alloc(0), headers: { 'Content-Type': 'image/png' } });
  assert.equal(r.status, 400);
  r = await api('POST', '/api/uploads', { raw: png, headers: { 'Content-Type': 'image/png' } });
  assert.equal(r.status, 401);
});

test('salas: criar, convite, canais, mensagens e permissões', async () => {
  let r = await api('POST', '/api/servers', { token: state.ana.token, body: { name: 'Galera do Fim de Semana' } });
  assert.equal(r.status, 201);
  const s = r.data;
  state.server = s;
  assert.equal(s.channels.length, 2);
  assert.deepEqual(s.channels.map((c) => c.type), ['text', 'voice']);
  assert.equal(s.members[0].role, 'owner');
  await state.wsAna.waitFor('server.create');

  r = await api('POST', '/api/servers/join', { token: state.bruno.token, body: { inviteCode: 'errado' } });
  assert.equal(r.status, 404);
  r = await api('POST', '/api/servers/join', { token: state.bruno.token, body: { inviteCode: `papo://convite/${s.inviteCode}` } });
  assert.equal(r.status, 200, JSON.stringify(r.data));
  assert.equal(r.data.members.length, 2);
  const added = await state.wsAna.waitFor('server.member.add');
  assert.equal(added.member.user.username, 'bruno');
  await state.wsBruno.waitFor('server.create', (d) => d.id === s.id);

  const text = s.channels.find((c) => c.type === 'text');
  r = await api('POST', `/api/channels/${text.id}/messages`, { token: state.bruno.token, body: { content: 'Bom dia, sala!' } });
  assert.equal(r.status, 201);
  await state.wsAna.waitFor('message.create', (d) => d.channelId === text.id);

  // só o dono cria canais
  r = await api('POST', `/api/servers/${s.id}/channels`, { token: state.bruno.token, body: { name: 'x' } });
  assert.equal(r.status, 403);
  r = await api('POST', `/api/servers/${s.id}/channels`, { token: state.ana.token, body: { name: 'Memes Bons', type: 'text' } });
  assert.equal(r.status, 201);
  assert.equal(r.data.name, 'memes-bons');
  await state.wsBruno.waitFor('channel.create', (d) => d.id === r.data.id);
  const memes = r.data;
  r = await api('POST', `/api/servers/${s.id}/channels`, { token: state.ana.token, body: { name: 'Jogatina', type: 'voice' } });
  assert.equal(r.data.type, 'voice');
  r = await api('PATCH', `/api/channels/${memes.id}`, { token: state.ana.token, body: { name: 'memes', topic: 'só os bons' } });
  assert.equal(r.data.topic, 'só os bons');
  r = await api('DELETE', `/api/channels/${memes.id}`, { token: state.ana.token });
  assert.equal(r.status, 200);
  await state.wsBruno.waitFor('channel.delete', (d) => d.id === memes.id);

  // carla (não membro) não vê nada
  r = await api('GET', `/api/servers/${s.id}`, { token: state.carla.token });
  assert.equal(r.status, 403);
  r = await api('POST', `/api/channels/${text.id}/messages`, { token: state.carla.token, body: { content: 'oi' } });
  assert.equal(r.status, 404);

  r = await api('PATCH', `/api/servers/${s.id}`, { token: state.ana.token, body: { name: 'Galera' } });
  assert.equal(r.data.name, 'Galera');
  await state.wsBruno.waitFor('server.update', (d) => d.name === 'Galera');

  r = await api('POST', `/api/servers/${s.id}/invite`, { token: state.ana.token });
  assert.notEqual(r.data.inviteCode, s.inviteCode);
  state.newInvite = r.data.inviteCode;

  r = await api('GET', '/api/servers', { token: state.bruno.token });
  assert.equal(r.data.length, 1);
});

test('voz: token LiveKit, estados de voz e saída ao desconectar', async () => {
  const voice = state.server.channels.find((c) => c.type === 'voice');
  let r = await api('POST', '/api/voice/token', { token: state.bruno.token, body: { channelId: voice.id } });
  assert.equal(r.status, 200, JSON.stringify(r.data));
  assert.equal(r.data.room, voice.id);
  assert.match(r.data.url, external ? /^wss:\/\/.+/ : /^ws:\/\/127\.0\.0\.1:\d+$/);
  const claims = JSON.parse(Buffer.from(r.data.token.split('.')[1], 'base64url').toString('utf8'));
  assert.equal(claims.sub, state.bruno.user.id);
  assert.equal(claims.video.room, voice.id);
  assert.equal(claims.video.roomJoin, true);
  assert.equal(claims.name, 'Bruno');

  r = await api('POST', '/api/voice/token', { token: state.carla.token, body: { channelId: voice.id } });
  assert.equal(r.status, 404);
  const text = state.server.channels.find((c) => c.type === 'text');
  r = await api('POST', '/api/voice/token', { token: state.bruno.token, body: { channelId: text.id } });
  assert.equal(r.status, 400);

  state.wsBruno.send('voice.join', { channelId: voice.id, muted: false, video: true });
  const st = await state.wsAna.waitFor('voice.state', (d) => d.userId === state.bruno.user.id && d.channelId === voice.id);
  assert.equal(st.video, true);
  assert.equal(st.serverId, state.server.id);

  state.wsBruno.send('voice.update', { muted: true, screen: true });
  const st2 = await state.wsAna.waitFor('voice.state', (d) => d.userId === state.bruno.user.id && d.muted);
  assert.equal(st2.screen, true);

  // Um novo cliente da Ana vê o estado de voz no "ready"
  const wsAna2 = await connectWs(state.ana.token);
  assert.ok(wsAna2.ready.voiceStates.some((v) => v.userId === state.bruno.user.id));
  assert.equal(wsAna2.ready.presences[state.bruno.user.id], 'online');
  wsAna2.close();

  // Bruno cai: sai da voz e fica offline
  state.wsBruno.close();
  const left = await state.wsAna.waitFor('voice.state', (d) => d.userId === state.bruno.user.id && d.channelId === null);
  assert.equal(left.previousChannelId, voice.id);
  await state.wsAna.waitFor('presence', (d) => d.userId === state.bruno.user.id && d.status === 'offline');
});

test('chamada privada: tocar, recusar, atender', async () => {
  const wsBruno = await connectWs(state.bruno.token);
  state.wsBruno = wsBruno;
  const dm = state.dm;

  // Ana liga com vídeo
  state.wsAna.send('voice.join', { channelId: dm.id, video: true });
  state.wsAna.send('call.ring', { channelId: dm.id, video: true });
  const inc = await wsBruno.waitFor('call.incoming');
  assert.equal(inc.channelId, dm.id);
  assert.equal(inc.video, true);
  assert.equal(inc.from.username, 'ana');
  const callMsg = await wsBruno.waitFor('message.create', (d) => d.kind === 'call');
  assert.equal(callMsg.author.username, 'ana');

  // Bruno recusa
  wsBruno.send('call.decline', { channelId: dm.id });
  await state.wsAna.waitFor('call.declined', (d) => d.channelId === dm.id);

  // Ana liga de novo, Bruno atende entrando no canal
  state.wsAna.send('call.ring', { channelId: dm.id, video: false });
  await wsBruno.waitFor('call.incoming');
  wsBruno.send('voice.join', { channelId: dm.id });
  const accepted = await state.wsAna.waitFor('call.accepted');
  assert.equal(accepted.userId, state.bruno.user.id);
  await wsBruno.waitFor('call.end', (d) => d.reason === 'answered');

  // Ana desliga, liga de novo e cancela saindo
  state.wsAna.send('voice.leave', {});
  await wsBruno.waitFor('voice.state', (d) => d.userId === state.ana.user.id && d.channelId === null);
  wsBruno.send('voice.leave', {});
  state.wsAna.send('voice.join', { channelId: dm.id });
  state.wsAna.send('call.ring', { channelId: dm.id });
  await wsBruno.waitFor('call.incoming');
  state.wsAna.send('voice.leave', {});
  const end = await wsBruno.waitFor('call.end', (d) => d.reason === 'cancelled');
  assert.equal(end.channelId, dm.id);

  // carla não pode ligar na DM dos dois
  const wsCarla = await connectWs(state.carla.token);
  wsCarla.send('call.ring', { channelId: dm.id });
  wsCarla.send('voice.join', { channelId: dm.id });
  await wsCarla.waitFor('error');
  wsCarla.close();
});

test('status (ocupado/invisível) e saída de sala', async () => {
  let r = await api('PATCH', '/api/me', { token: state.bruno.token, body: { statusPref: 'dnd' } });
  assert.equal(r.data.statusPref, 'dnd');
  await state.wsAna.waitFor('presence', (d) => d.userId === state.bruno.user.id && d.status === 'dnd');
  r = await api('PATCH', '/api/me', { token: state.bruno.token, body: { statusPref: 'invisible' } });
  await state.wsAna.waitFor('presence', (d) => d.userId === state.bruno.user.id && d.status === 'offline');
  r = await api('PATCH', '/api/me', { token: state.bruno.token, body: { statusPref: 'online' } });
  await state.wsAna.waitFor('presence', (d) => d.userId === state.bruno.user.id && d.status === 'online');

  r = await api('PATCH', '/api/me', { token: state.bruno.token, body: { newPassword: 'novasenha', currentPassword: 'errada' } });
  assert.equal(r.status, 400);
  r = await api('PATCH', '/api/me', { token: state.bruno.token, body: { newPassword: 'novasenha', currentPassword: 'senha456' } });
  assert.equal(r.status, 200);
  state.bruno.token = r.data.token; // a sessão antiga acaba quando a senha muda
  r = await api('POST', '/api/auth/login', { body: { username: 'bruno', password: 'novasenha' } });
  assert.equal(r.status, 200);

  r = await api('POST', `/api/servers/${state.server.id}/leave`, { token: state.ana.token });
  assert.equal(r.status, 400, 'dono não sai');
  r = await api('POST', `/api/servers/${state.server.id}/leave`, { token: state.bruno.token });
  assert.equal(r.status, 200);
  await state.wsAna.waitFor('server.member.remove', (d) => d.userId === state.bruno.user.id);

  // expulsar
  await api('POST', '/api/servers/join', { token: state.carla.token, body: { inviteCode: state.newInvite } });
  r = await api('DELETE', `/api/servers/${state.server.id}/members/${state.carla.user.id}`, { token: state.ana.token });
  assert.equal(r.status, 200);

  r = await api('DELETE', `/api/servers/${state.server.id}`, { token: state.ana.token });
  assert.equal(r.status, 200);
  await state.wsAna.waitFor('server.delete', (d) => d.id === state.server.id);
  r = await api('GET', '/api/servers', { token: state.ana.token });
  assert.equal(r.data.length, 0);

  state.wsAna.close();
  state.wsBruno.close();
});

test('e-mail na conta, entrar pelo e-mail e sessão renovada', async () => {
  let r = await api('POST', '/api/auth/register', { body: { username: 'duda', password: 'senha111', email: ' Duda@Exemplo.com ' } });
  assert.equal(r.status, 201, JSON.stringify(r.data));
  assert.equal(r.data.user.email, 'duda@exemplo.com');
  state.duda = r.data;

  r = await api('POST', '/api/auth/register', { body: { username: 'eva', password: 'senha222', email: 'DUDA@exemplo.com' } });
  assert.equal(r.status, 409);
  assert.equal(r.data.error.code, 'email_taken');
  r = await api('POST', '/api/auth/register', { body: { username: 'eva', password: 'senha222', email: 'sem-arroba' } });
  assert.equal(r.status, 400);
  r = await api('POST', '/api/auth/register', { body: { username: 'eva', password: 'senha222', email: 'eva@x.com\r\nBcc: a@b.c' } });
  assert.equal(r.status, 400);

  r = await api('POST', '/api/auth/login', { body: { username: 'duda@exemplo.com', password: 'senha111' } });
  assert.equal(r.status, 200);

  // Trocar o e-mail pede a senha atual.
  r = await api('PATCH', '/api/me', { token: state.ana.token, body: { email: 'ana@exemplo.com' } });
  assert.equal(r.status, 400);
  r = await api('PATCH', '/api/me', { token: state.ana.token, body: { email: 'ana@exemplo.com', currentPassword: 'girassol42' } });
  assert.equal(r.status, 200, JSON.stringify(r.data));
  assert.equal(r.data.email, 'ana@exemplo.com');
  r = await api('PATCH', '/api/me', { token: state.ana.token, body: { email: '' } });
  assert.equal(r.data.error.code, 'email_required');
  r = await api('PATCH', '/api/me', { token: state.bruno.token, body: { email: 'ana@exemplo.com', currentPassword: 'novasenha' } });
  assert.equal(r.status, 409);
  // Os outros não veem o e-mail.
  r = await api('GET', `/api/users/${state.ana.user.id}`, { token: state.bruno.token });
  assert.equal(r.data.email, undefined);

  r = await api('POST', '/api/auth/refresh', { token: state.duda.token });
  assert.equal(r.status, 200);
  assert.ok(r.data.token);
  r = await api('GET', '/api/me', { token: r.data.token });
  assert.equal(r.data.username, 'duda');
  r = await api('POST', '/api/auth/refresh');
  assert.equal(r.status, 401);
});

test('esqueci a senha: código por e-mail', async (t) => {
  if (external && !process.env.PAPO_TEST_SMTP_PORT) return t.skip('sem SMTP de teste');
  let r = await api('GET', '/api/health');
  assert.equal(r.data.passwordReset, true);

  r = await api('POST', '/api/auth/forgot', { body: { login: 'ninguem' } });
  assert.equal(r.status, 404);

  const before = mails.length;
  r = await api('POST', '/api/auth/forgot', { body: { login: 'DUDA@exemplo.com' } });
  assert.equal(r.status, 200, JSON.stringify(r.data));
  assert.equal(r.data.email, 'du***@exemplo.com');
  assert.equal(mails.length, before + 1);
  const raw = mails.at(-1);
  assert.match(raw, /^To: <duda@exemplo\.com>$/m);
  const code = mailText(raw).match(/\b(\d{6})\b/)[1];

  const wrong = code === '000000' ? '111111' : '000000';
  r = await api('POST', '/api/auth/reset', { body: { login: 'duda', code: wrong, password: 'nova12345' } });
  assert.equal(r.status, 400);
  assert.equal(r.data.error.code, 'bad_code');

  r = await api('POST', '/api/auth/reset', { body: { login: 'duda', code, password: 'nova12345' } });
  assert.equal(r.status, 200, JSON.stringify(r.data));
  const fresh = r.data.token;
  // A sessão antiga acabou; a nova funciona.
  assert.equal((await api('GET', '/api/me', { token: state.duda.token })).status, 401);
  assert.equal((await api('GET', '/api/me', { token: fresh })).status, 200);
  assert.equal((await api('POST', '/api/auth/login', { body: { username: 'duda', password: 'senha111' } })).status, 401);
  assert.equal((await api('POST', '/api/auth/login', { body: { username: 'duda', password: 'nova12345' } })).status, 200);
  // O código só vale uma vez.
  r = await api('POST', '/api/auth/reset', { body: { login: 'duda', code, password: 'outra1234' } });
  assert.equal(r.data.error.code, 'code_expired');

  // Cinco erros e o código para de valer.
  await api('POST', '/api/auth/forgot', { body: { login: 'duda' } });
  const code2 = lastCode('duda@exemplo.com', 'nova senha');
  const bad2 = code2 === '000000' ? '111111' : '000000';
  for (let i = 0; i < 5; i++) await api('POST', '/api/auth/reset', { body: { login: 'duda', code: bad2, password: 'outra1234' } });
  r = await api('POST', '/api/auth/reset', { body: { login: 'duda', code: code2, password: 'outra1234' } });
  assert.equal(r.data.error.code, 'code_expired');

  // Trocar a senha nas configurações encerra as outras sessões e devolve uma nova.
  r = await api('PATCH', '/api/me', { token: fresh, body: { currentPassword: 'nova12345', newPassword: 'mais12345' } });
  assert.equal(r.status, 200);
  assert.ok(r.data.token);
  assert.equal((await api('GET', '/api/me', { token: fresh })).status, 401);
  assert.equal((await api('GET', '/api/me', { token: r.data.token })).status, 200);
});

test('confirmar o e-mail', async (t) => {
  if (external && !process.env.PAPO_TEST_SMTP_PORT) return t.skip('sem SMTP de teste');
  let r = await api('GET', '/api/me/security', { token: state.carla.token });
  assert.equal(r.status, 200);
  assert.equal(r.data.emailVerified, false);
  assert.equal(r.data.twoFactor, null);
  assert.equal(r.data.loginAlerts, true);

  r = await api('POST', '/api/me/email/send-code', { token: state.carla.token });
  assert.equal(r.status, 200, JSON.stringify(r.data));
  assert.equal(r.data.email, 'ca***@exemplo.com');
  const code = lastCode('carla@exemplo.com', 'confirmar');
  assert.ok(code);
  r = await api('POST', '/api/me/email/verify', { token: state.carla.token, body: { code: code === '000000' ? '111111' : '000000' } });
  assert.equal(r.data.error.code, 'bad_code');
  r = await api('POST', '/api/me/email/verify', { token: state.carla.token, body: { code } });
  assert.equal(r.status, 200);
  assert.equal(r.data.emailVerified, true);
  r = await api('POST', '/api/me/email/send-code', { token: state.carla.token });
  assert.equal(r.data.alreadyVerified, true);
});

test('aparelhos conectados: lista, desconectar um, desconectar os outros, sair', async (t) => {
  // Novo acesso com e-mail confirmado: chega o aviso por e-mail.
  const before = mails.length;
  let r = await api('POST', '/api/auth/login', { body: { username: 'carla', password: 'senha789', device: 'Android · Celular da Carla' } });
  assert.equal(r.status, 200);
  const phone = r.data.token;
  if (!external || process.env.PAPO_TEST_SMTP_PORT) {
    for (let i = 0; i < 50 && !mails.slice(before).some((m) => mailText(m).includes('acabou de ser acessada')); i++) await waitMs(50);
    const alert = mails.slice(before).map(mailText).find((m) => m.includes('acabou de ser acessada'));
    assert.ok(alert, 'aviso de novo acesso');
    assert.match(alert, /Android · Celular da Carla/);
  }

  r = await api('GET', '/api/me/sessions', { token: phone });
  assert.equal(r.status, 200);
  const mine = r.data.find((s) => s.current);
  assert.equal(mine.device, 'Android · Celular da Carla');
  const other = r.data.find((s) => !s.current);
  assert.ok(other, 'o aparelho do cadastro também aparece');

  // O PC (token do cadastro) está conectado: ao ser desconectado, recebe o aviso e cai.
  const ws = await connectWs(state.carla.token);
  r = await api('GET', '/api/me/sessions', { token: phone });
  assert.equal(r.data.find((s) => s.id === other.id).online, true);
  r = await api('DELETE', `/api/me/sessions/${mine.id}`, { token: phone });
  assert.equal(r.status, 400, 'este aparelho sai pelo "Sair"');
  r = await api('DELETE', '/api/me/sessions/nao-existe', { token: phone });
  assert.equal(r.status, 404);
  r = await api('DELETE', `/api/me/sessions/${other.id}`, { token: phone });
  assert.equal(r.status, 200);
  await ws.waitFor('session.revoked');
  assert.equal((await api('GET', '/api/me', { token: state.carla.token })).status, 401);

  // Desconectar todos os outros.
  r = await api('POST', '/api/auth/login', { body: { username: 'carla', password: 'senha789', device: 'Windows · PC' } });
  const pc = r.data.token;
  r = await api('POST', '/api/me/sessions/logout-others', { token: phone });
  assert.equal(r.status, 200);
  assert.equal((await api('GET', '/api/me', { token: pc })).status, 401);
  assert.equal((await api('GET', '/api/me', { token: phone })).status, 200);
  assert.equal((await api('GET', '/api/me', { token: r.data.token })).status, 200);

  // Sair desconecta só este aparelho.
  r = await api('POST', '/api/auth/logout', { token: phone });
  assert.equal(r.status, 200);
  assert.equal((await api('GET', '/api/me', { token: phone })).status, 401);

  r = await api('POST', '/api/auth/login', { body: { username: 'carla', password: 'senha789' } });
  state.carla.token = r.data.token;

  // Tokens antigos (de antes da lista de aparelhos) continuam valendo, até "desconectar os outros".
  if (external) return t.diagnostic('token antigo: só no Node');
  // (a ana nunca trocou a senha nem desconectou aparelhos; o bruno trocou a senha, então os dele já caíram)
  assert.equal((await api('GET', '/api/me', { token: signToken(app.cfg, app.model.userRow(state.bruno.user.id)) })).status, 401);
  const legacy = signToken(app.cfg, app.model.userRow(state.ana.user.id));
  r = await api('POST', '/api/auth/refresh', { token: legacy, body: { device: 'iPhone' } });
  assert.equal(r.status, 200, 'token antigo ainda vale');
  const upgraded = r.data.token;
  r = await api('GET', '/api/me/sessions', { token: upgraded });
  assert.ok(r.data.some((s) => s.current && s.device === 'iPhone'));
  r = await api('POST', '/api/me/sessions/logout-others', { token: upgraded });
  assert.equal((await api('GET', '/api/me', { token: legacy })).status, 401);
  assert.equal((await api('GET', '/api/me', { token: upgraded })).status, 200);
  assert.equal((await api('GET', '/api/me', { token: state.ana.token })).status, 401, 'o aparelho do cadastro caiu junto');
});

test('verificação em 2 etapas com app autenticador e códigos de recuperação', async () => {
  const tok = state.carla.token;
  let r = await api('POST', '/api/me/2fa/totp/setup', { token: tok, body: { password: 'errada' } });
  assert.equal(r.data.error.code, 'bad_password');
  r = await api('POST', '/api/me/2fa/totp/setup', { token: tok, body: { password: 'senha789' } });
  assert.equal(r.status, 200);
  const { secret, uri } = r.data;
  assert.match(uri, /^otpauth:\/\/totp\/Papo%3Acarla\?secret=[A-Z2-7]+&issuer=Papo/);

  const step = nowStep();
  r = await api('POST', '/api/me/2fa/totp/enable', { token: tok, body: { code: totpCode(secret, step + 50) } });
  assert.equal(r.data.error.code, 'bad_code');
  r = await api('POST', '/api/me/2fa/totp/enable', { token: tok, body: { code: totpCode(secret, step) } });
  assert.equal(r.status, 200, JSON.stringify(r.data));
  assert.equal(r.data.twoFactor, 'totp');
  assert.equal(r.data.backupCodes.length, 10);
  const backup = r.data.backupCodes;

  // Entrar agora pede o código: a senha sozinha não basta.
  r = await api('POST', '/api/auth/login', { body: { username: 'carla', password: 'senha789' } });
  assert.equal(r.status, 200);
  assert.equal(r.data.token, undefined);
  assert.equal(r.data.twoFactor.method, 'totp');
  const ticket = r.data.twoFactor.ticket;
  assert.equal((await api('GET', '/api/me', { token: ticket })).status, 401, 'o bilhete não é uma sessão');
  r = await api('POST', '/api/auth/2fa', { body: { ticket: tok, code: totpCode(secret, step + 1) } });
  assert.equal(r.data.error.code, 'ticket_expired', 'uma sessão não é um bilhete');
  r = await api('POST', '/api/auth/2fa', { body: { ticket, code: '123456' === totpCode(secret, step + 1) ? '654321' : '123456' } });
  assert.equal(r.data.error.code, 'bad_code');
  r = await api('POST', '/api/auth/2fa', { body: { ticket, code: totpCode(secret, step), device: 'Teste' } });
  assert.equal(r.data.error?.code, 'bad_code', 'o código já usado não vale de novo');
  r = await api('POST', '/api/auth/2fa', { body: { ticket, code: totpCode(secret, step + 1), device: 'Teste' } });
  assert.equal(r.status, 200, JSON.stringify(r.data));
  assert.ok(r.data.token);
  assert.equal((await api('GET', '/api/me', { token: r.data.token })).status, 200);

  // Código de recuperação: vale uma vez só (maiúsculas e sem traço também servem).
  const code = backup[0].toUpperCase().replace('-', '');
  r = await api('POST', '/api/auth/2fa', { body: { ticket, code } });
  assert.equal(r.status, 200, JSON.stringify(r.data));
  r = await api('POST', '/api/auth/2fa', { body: { ticket, code } });
  assert.equal(r.data.error.code, 'bad_code');
  r = await api('GET', '/api/me/security', { token: tok });
  assert.equal(r.data.backupCodesLeft, 9);

  r = await api('POST', '/api/me/2fa/backup-codes', { token: tok, body: { password: 'senha789' } });
  assert.equal(r.data.backupCodes.length, 10);
  r = await api('POST', '/api/auth/2fa', { body: { ticket, code: backup[1] } });
  assert.equal(r.data.error.code, 'bad_code', 'os códigos antigos param de valer');

  r = await api('POST', '/api/me/2fa/disable', { token: tok, body: { password: 'errada' } });
  assert.equal(r.status, 400);
  r = await api('POST', '/api/me/2fa/disable', { token: tok, body: { password: 'senha789' } });
  assert.equal(r.status, 200);
  assert.equal(r.data.twoFactor, null);
  r = await api('POST', '/api/auth/login', { body: { username: 'carla', password: 'senha789' } });
  assert.ok(r.data.token);
});

test('verificação em 2 etapas por e-mail', async (t) => {
  if (external && !process.env.PAPO_TEST_SMTP_PORT) return t.skip('sem SMTP de teste');
  const tok = state.carla.token;
  // bruno não confirmou o e-mail: não pode ligar por e-mail.
  let r = await api('POST', '/api/me/2fa/email/enable', { token: state.bruno.token, body: { password: 'novasenha' } });
  assert.equal(r.data.error.code, 'email_not_verified');
  r = await api('POST', '/api/me/2fa/email/enable', { token: tok, body: { password: 'senha789' } });
  assert.equal(r.status, 200, JSON.stringify(r.data));
  assert.equal(r.data.twoFactor, 'email');

  r = await api('PATCH', '/api/me', { token: tok, body: { email: 'carla2@exemplo.com', currentPassword: 'senha789' } });
  assert.equal(r.data.error.code, 'two_factor_email', 'não troca o e-mail com a 2ª etapa por e-mail ligada');

  r = await api('POST', '/api/auth/login', { body: { username: 'carla', password: 'senha789' } });
  assert.equal(r.data.twoFactor.method, 'email');
  assert.equal(r.data.twoFactor.email, 'ca***@exemplo.com');
  const ticket = r.data.twoFactor.ticket;
  r = await api('POST', '/api/auth/2fa/resend', { body: { ticket } });
  assert.equal(r.status, 200);
  const code = lastCode('carla@exemplo.com', 'terminar de entrar');
  r = await api('POST', '/api/auth/2fa', { body: { ticket, code } });
  assert.equal(r.status, 200, JSON.stringify(r.data));
  assert.ok(r.data.token);
  r = await api('POST', '/api/auth/2fa', { body: { ticket, code } });
  assert.equal(r.data.error.code, 'code_expired', 'o código vale uma vez');

  r = await api('POST', '/api/me/2fa/disable', { token: tok, body: { password: 'senha789' } });
  assert.equal(r.data.twoFactor, null);
});

test('muitas senhas erradas travam a conta por um tempo', async () => {
  let r = await api('POST', '/api/auth/register', { body: { username: 'fabio', password: 'abacaxi77', email: 'fabio@exemplo.com' } });
  assert.equal(r.status, 201);
  for (let i = 0; i < 10; i++) {
    r = await api('POST', '/api/auth/login', { body: { username: 'fabio', password: `errada${i}` } });
    assert.equal(r.status, 401);
  }
  r = await api('POST', '/api/auth/login', { body: { username: 'fabio', password: 'abacaxi77' } });
  assert.equal(r.status, 429);
  assert.equal(r.data.error.code, 'account_locked');
});

test('perfil: capa, cores (qualquer cor) e trocar o @', async () => {
  const reg = await api('POST', '/api/auth/register', { body: { username: 'gabi', password: 'pitanga88', email: 'gabi@exemplo.com', displayName: 'Gabi ✨ Souza' } });
  assert.equal(reg.status, 201, JSON.stringify(reg.data));
  const token = reg.data.token;
  assert.equal(reg.data.user.displayName, 'Gabi ✨ Souza'); // o nome pode ter emoji e acento
  assert.equal(reg.data.user.bannerUrl, null);
  assert.equal(reg.data.user.accent2, null);
  assert.ok(reg.data.user.createdAt > 0);

  const png = Buffer.from('89504e470d0a1a0a0000000d4948445200000001000000010806000000', 'hex');
  const up = await api('POST', '/api/uploads', { token, raw: png, headers: { 'Content-Type': 'image/png', 'X-Filename': 'capa.png' } });
  assert.equal(up.status, 201);

  // capa + cor pronta + segunda cor personalizada
  const custom = 0x1000000 + 0x12ab34;
  let r = await api('PATCH', '/api/me', { token, body: { bannerUrl: up.data.url, accent: 12, accent2: custom } });
  assert.equal(r.status, 200, JSON.stringify(r.data));
  assert.equal(r.data.bannerUrl, up.data.url);
  assert.equal(r.data.accent, 12);
  assert.equal(r.data.accent2, custom);
  r = await api('GET', `/api/users/${reg.data.user.id}`, { token });
  assert.equal(r.status, 200, JSON.stringify(r.data));
  assert.equal(r.data.bannerUrl, up.data.url);
  assert.equal(r.data.accent2, custom);
  assert.ok(r.data.createdAt > 0);

  // qualquer cor no lugar da cor pronta; e voltar a segunda cor para automática
  r = await api('PATCH', '/api/me', { token, body: { accent: 0x1000000 + 0xff00aa, accent2: null, bannerUrl: null } });
  assert.equal(r.data.accent, 0x1000000 + 0xff00aa);
  assert.equal(r.data.accent2, null);
  assert.equal(r.data.bannerUrl, null);
  for (const bad of [16, -1, 0x2000000, 'azul', 1.5]) {
    r = await api('PATCH', '/api/me', { token, body: { accent: bad } });
    assert.equal(r.status, 400, `cor ${bad}`);
  }
  r = await api('PATCH', '/api/me', { token, body: { bannerUrl: 'https://exemplo.com/x.png' } });
  assert.equal(r.status, 400);

  // trocar o @ pede a senha, não pode repetir e não pode ter caracteres estranhos
  r = await api('PATCH', '/api/me', { token, body: { username: 'gabi.souza' } });
  assert.equal(r.status, 400);
  r = await api('PATCH', '/api/me', { token, body: { username: 'gabi.souza', currentPassword: 'errada123' } });
  assert.equal(r.data.error.code, 'bad_password');
  r = await api('PATCH', '/api/me', { token, body: { username: state.ana.user.username, currentPassword: 'pitanga88' } });
  assert.equal(r.status, 409);
  assert.equal(r.data.error.code, 'username_taken');
  r = await api('PATCH', '/api/me', { token, body: { username: 'gabi souza!', currentPassword: 'pitanga88' } });
  assert.equal(r.status, 400);
  r = await api('PATCH', '/api/me', { token, body: { username: '@Gabi.Souza', currentPassword: 'pitanga88' } });
  assert.equal(r.status, 200, JSON.stringify(r.data));
  assert.equal(r.data.username, 'gabi.souza');
  // mesmo @ de antes (só mudando maiúsculas) não pede senha
  r = await api('PATCH', '/api/me', { token, body: { username: 'GABI.SOUZA', about: 'oi' } });
  assert.equal(r.status, 200);
  // entra com o @ novo; o antigo fica livre
  r = await api('POST', '/api/auth/login', { body: { username: 'gabi.souza', password: 'pitanga88' } });
  assert.equal(r.status, 200);
  r = await api('POST', '/api/auth/login', { body: { username: 'gabi', password: 'pitanga88' } });
  assert.equal(r.status, 401);
});
