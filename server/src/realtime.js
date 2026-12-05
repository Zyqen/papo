// Tempo real via WebSocket: presença, mensagens, digitação, estados de voz e chamadas.
import { WebSocketServer } from 'ws';

const RING_TIMEOUT_MS = 45_000;

export class Hub {
  constructor({ model, log }) {
    this.model = model;
    this.log = log;
    /** @type {Map<string, Set<import('ws').WebSocket>>} */
    this.sockets = new Map();
    /** userId -> { channelId, serverId, muted, deafened, video, screen, joinedAt } */
    this.voice = new Map();
    /** channelId -> { channelId, fromId, toId, video, at, timer } */
    this.calls = new Map();
    this.wss = new WebSocketServer({ noServer: true, maxPayload: 64 * 1024 });
    this.heartbeat = setInterval(() => this.#sweep(), 25_000);
    this.heartbeat.unref?.();
  }

  close() {
    this.closed = true;
    clearInterval(this.heartbeat);
    for (const c of this.calls.values()) clearTimeout(c.timer);
    for (const set of this.sockets.values()) for (const ws of set) ws.terminate();
    this.wss.close();
  }

  #sweep() {
    for (const set of this.sockets.values()) {
      for (const ws of set) {
        if (ws.isAlive === false) {
          ws.terminate();
          continue;
        }
        ws.isAlive = false;
        try {
          ws.ping();
        } catch {}
      }
    }
  }

  // ---------- envio ----------
  send(userId, t, d) {
    const set = this.sockets.get(userId);
    if (!set) return;
    const data = JSON.stringify({ t, d });
    for (const ws of set) if (ws.readyState === 1) ws.send(data);
  }
  sendMany(userIds, t, d, exceptUserId) {
    const data = JSON.stringify({ t, d });
    for (const id of new Set(userIds)) {
      if (id === exceptUserId) continue;
      const set = this.sockets.get(id);
      if (!set) continue;
      for (const ws of set) if (ws.readyState === 1) ws.send(data);
    }
  }

  // ---------- presença ----------
  isOnline(userId) {
    return (this.sockets.get(userId)?.size ?? 0) > 0;
  }
  presenceOf(userId, statusPref) {
    if (!this.isOnline(userId)) return 'offline';
    const pref = statusPref ?? this.model.userRow(userId)?.status_pref ?? 'online';
    return pref === 'invisible' ? 'offline' : pref;
  }
  broadcastPresence(userId) {
    const status = this.presenceOf(userId);
    this.sendMany(this.model.audienceOf(userId), 'presence', { userId, status });
  }

  // ---------- estados de voz ----------
  voiceStatePayload(userId) {
    const s = this.voice.get(userId);
    return s ? { userId, ...s } : null;
  }
  visibleVoiceStates(userId) {
    const out = [];
    for (const [uid, s] of this.voice) {
      const c = this.model.channelRow(s.channelId);
      if (c && this.model.canAccess(userId, c)) out.push({ userId: uid, ...s });
    }
    return out;
  }
  #broadcastVoice(channel, payload) {
    this.sendMany(this.model.channelAudience(channel), 'voice.state', payload);
  }
  leaveVoice(userId) {
    const s = this.voice.get(userId);
    if (!s) return;
    this.voice.delete(userId);
    const c = this.model.channelRow(s.channelId);
    if (c) this.#broadcastVoice(c, { userId, channelId: null, previousChannelId: s.channelId, serverId: s.serverId });
    // Se quem saiu estava chamando alguém, cancela o toque.
    const call = this.calls.get(s.channelId);
    if (call && call.fromId === userId) this.#endCall(call, 'cancelled');
  }
  /** Quando um canal some (apagado), tira todo mundo dele. */
  dropChannel(channelId) {
    for (const [uid, s] of [...this.voice]) if (s.channelId === channelId) this.leaveVoice(uid);
  }

  // ---------- chamadas privadas ----------
  #endCall(call, reason) {
    clearTimeout(call.timer);
    this.calls.delete(call.channelId);
    this.sendMany([call.fromId, call.toId], 'call.end', { channelId: call.channelId, reason });
  }
  pendingCallsFor(userId) {
    const out = [];
    for (const c of this.calls.values()) {
      if (c.toId === userId) out.push({ channelId: c.channelId, from: this.model.publicUserById(c.fromId), video: c.video });
    }
    return out;
  }

  // ---------- conexão ----------
  handleUpgrade(req, socket, head, user) {
    this.wss.handleUpgrade(req, socket, head, (ws) => this.#onConnection(ws, user));
  }

  #onConnection(ws, userRow) {
    const userId = userRow.id;
    ws.isAlive = true;
    ws.on('pong', () => (ws.isAlive = true));
    let set = this.sockets.get(userId);
    const firstSocket = !set || set.size === 0;
    if (!set) {
      set = new Set();
      this.sockets.set(userId, set);
    }
    set.add(ws);

    const audience = this.model.audienceOf(userId);
    const presences = {};
    for (const id of audience) presences[id] = this.presenceOf(id);
    ws.send(
      JSON.stringify({
        t: 'ready',
        d: {
          userId,
          presences,
          voiceStates: this.visibleVoiceStates(userId),
          calls: this.pendingCallsFor(userId),
        },
      }),
    );
    if (firstSocket) this.broadcastPresence(userId);

    ws.on('message', (raw) => {
      if (this.closed) return;
      let msg;
      try {
        msg = JSON.parse(raw.toString());
      } catch {
        return;
      }
      try {
        this.#onClientEvent(ws, userId, msg?.t, msg?.d ?? {});
      } catch (e) {
        this.log.error('erro ao processar evento', msg?.t, e);
      }
    });
    ws.on('close', () => {
      set.delete(ws);
      if (this.closed) return;
      if (set.size === 0) {
        this.sockets.delete(userId);
        // Sem nenhuma conexão: sai da voz e fica offline.
        if (ws.voiceChannelId) this.leaveVoice(userId);
        this.broadcastPresence(userId);
      } else if (ws.voiceChannelId && this.voice.get(userId)?.channelId === ws.voiceChannelId) {
        // A conexão que estava na chamada caiu, mas o usuário tem outra aberta.
        const stillInVoice = [...set].some((o) => o.voiceChannelId === ws.voiceChannelId);
        if (!stillInVoice) this.leaveVoice(userId);
      }
    });
  }

  #onClientEvent(ws, userId, t, d) {
    const m = this.model;
    switch (t) {
      case 'ping':
        ws.send(JSON.stringify({ t: 'pong', d: { now: Date.now() } }));
        return;

      case 'typing': {
        const c = m.channelRow(String(d.channelId ?? ''));
        if (!c || c.type === 'voice' || !m.canAccess(userId, c)) return;
        this.sendMany(m.channelAudience(c), 'typing', { channelId: c.id, userId }, userId);
        return;
      }

      case 'voice.join': {
        const c = m.channelRow(String(d.channelId ?? ''));
        if (!c || c.type === 'text' || !m.canAccess(userId, c)) {
          ws.send(JSON.stringify({ t: 'error', d: { message: 'Canal de voz inválido.' } }));
          return;
        }
        const prev = this.voice.get(userId);
        if (prev && prev.channelId !== c.id) this.leaveVoice(userId);
        // Só uma conexão por vez fica marcada como "na voz".
        for (const o of this.sockets.get(userId) ?? []) if (o !== ws) o.voiceChannelId = undefined;
        ws.voiceChannelId = c.id;
        const state = {
          channelId: c.id,
          serverId: c.server_id ?? null,
          muted: !!d.muted,
          deafened: !!d.deafened,
          video: !!d.video,
          screen: !!d.screen,
          joinedAt: prev?.channelId === c.id ? prev.joinedAt : Date.now(),
        };
        this.voice.set(userId, state);
        this.#broadcastVoice(c, { userId, ...state });
        // Atender uma chamada privada = entrar no canal dela.
        const call = this.calls.get(c.id);
        if (call && call.toId === userId) {
          clearTimeout(call.timer);
          this.calls.delete(c.id);
          this.send(call.fromId, 'call.accepted', { channelId: c.id, userId });
          this.send(userId, 'call.end', { channelId: c.id, reason: 'answered' });
        }
        return;
      }

      case 'voice.update': {
        const s = this.voice.get(userId);
        if (!s || ws.voiceChannelId !== s.channelId) return;
        for (const k of ['muted', 'deafened', 'video', 'screen']) if (k in d) s[k] = !!d[k];
        const c = m.channelRow(s.channelId);
        if (c) this.#broadcastVoice(c, { userId, ...s });
        return;
      }

      case 'voice.leave': {
        const s = this.voice.get(userId);
        if (s && ws.voiceChannelId === s.channelId) {
          ws.voiceChannelId = undefined;
          this.leaveVoice(userId);
        }
        return;
      }

      case 'call.ring': {
        const c = m.channelRow(String(d.channelId ?? ''));
        if (!c || c.type !== 'dm' || !m.canAccess(userId, c)) return;
        const toId = m.dmMemberIds(c.id).find((id) => id !== userId);
        if (!toId) return;
        const existing = this.calls.get(c.id);
        if (existing) clearTimeout(existing.timer);
        const call = { channelId: c.id, fromId: userId, toId, video: !!d.video, at: Date.now() };
        call.timer = setTimeout(() => {
          if (this.calls.get(c.id) === call) this.#endCall(call, 'timeout');
        }, RING_TIMEOUT_MS);
        call.timer.unref?.();
        this.calls.set(c.id, call);
        const msg = m.createMessage({ channelId: c.id, authorId: userId, content: '', kind: 'call' });
        this.sendMany([userId, toId], 'message.create', msg);
        this.send(toId, 'call.incoming', { channelId: c.id, from: m.publicUserById(userId), video: call.video });
        return;
      }

      case 'call.decline': {
        const call = this.calls.get(String(d.channelId ?? ''));
        if (!call || call.toId !== userId) return;
        clearTimeout(call.timer);
        this.calls.delete(call.channelId);
        this.send(call.fromId, 'call.declined', { channelId: call.channelId, userId });
        this.send(userId, 'call.end', { channelId: call.channelId, reason: 'declined' });
        return;
      }

      case 'call.cancel': {
        const call = this.calls.get(String(d.channelId ?? ''));
        if (!call || call.fromId !== userId) return;
        this.#endCall(call, 'cancelled');
        return;
      }

      default:
        return;
    }
  }
}
