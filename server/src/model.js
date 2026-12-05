// Acesso a dados e serialização (o que os apps recebem em JSON).
import { newId, newInviteCode } from './ids.js';

export const USER_COLS =
  'u.id, u.username, u.display_name, u.avatar_url, u.accent, u.about, u.banner_url, u.accent2, u.created_at AS user_created_at';

export function publicUser(row) {
  if (!row) return null;
  return {
    id: row.id,
    username: row.username,
    displayName: row.display_name,
    avatarUrl: row.avatar_url ?? null,
    accent: row.accent ?? 0,
    about: row.about ?? '',
    bannerUrl: row.banner_url ?? null,
    accent2: row.accent2 ?? null,
    // Desde quando a pessoa está no Papo (linhas da tabela users têm created_at).
    createdAt: row.user_created_at ?? row.created_at ?? null,
  };
}

export function selfUser(row) {
  return {
    ...publicUser(row),
    statusPref: row.status_pref,
    createdAt: row.created_at,
    email: row.email ?? null,
    emailVerified: !!row.email && !!row.email_verified_at,
    twoFactor: row.two_factor ?? null,
  };
}

export class Model {
  constructor(db) {
    this.db = db;
  }

  // ---------- usuários ----------
  userRow(id) {
    return this.db.get('SELECT * FROM users WHERE id = ?', id);
  }
  userByEmail(email) {
    return this.db.get('SELECT * FROM users WHERE email = ? COLLATE NOCASE', email);
  }
  userByUsername(username) {
    return this.db.get('SELECT * FROM users WHERE username = ?', username);
  }
  // ---------- aparelhos (sessões) ----------
  createSession(userId, { device = '', place = '' } = {}) {
    const id = newId();
    const now = Date.now();
    this.db.run(
      'INSERT INTO sessions (id, user_id, device, place, created_at, last_seen_at) VALUES (?, ?, ?, ?, ?, ?)',
      id, userId, device, place, now, now,
    );
    return id;
  }
  sessionRow(id) {
    return this.db.get('SELECT * FROM sessions WHERE id = ?', id);
  }
  touchSession(id, now = Date.now()) {
    this.db.run('UPDATE sessions SET last_seen_at = ? WHERE id = ?', now, id);
  }
  sessionsOf(userId) {
    return this.db.all('SELECT * FROM sessions WHERE user_id = ? ORDER BY last_seen_at DESC', userId);
  }
  deleteSession(userId, id) {
    return this.db.run('DELETE FROM sessions WHERE id = ? AND user_id = ?', id, userId);
  }
  /** Apaga todas as sessões do usuário menos [keepId] (e derruba os tokens antigos, sem aparelho). */
  deleteOtherSessions(userId, keepId = null) {
    this.db.run('DELETE FROM sessions WHERE user_id = ? AND id IS NOT ?', userId, keepId);
    this.db.run('UPDATE users SET sessions_epoch = ? WHERE id = ?', Date.now(), userId);
  }

  publicUserById(id) {
    return publicUser(this.db.get(`SELECT ${USER_COLS} FROM users u WHERE u.id = ?`, id));
  }

  // ---------- amizades ----------
  friendship(a, b) {
    return this.db.get(
      'SELECT * FROM friendships WHERE (requester_id = ? AND addressee_id = ?) OR (requester_id = ? AND addressee_id = ?)',
      a, b, b, a,
    );
  }
  areFriends(a, b) {
    const f = this.friendship(a, b);
    return !!f && f.status === 'accepted';
  }
  friendsOf(userId) {
    const rows = this.db.all(
      `SELECT f.requester_id, f.addressee_id, f.status, f.created_at, ${USER_COLS}
         FROM friendships f
         JOIN users u ON u.id = CASE WHEN f.requester_id = ? THEN f.addressee_id ELSE f.requester_id END
        WHERE f.requester_id = ? OR f.addressee_id = ?
        ORDER BY u.display_name COLLATE NOCASE`,
      userId, userId, userId,
    );
    return rows.map((r) => ({
      user: publicUser(r),
      status: r.status === 'accepted' ? 'accepted' : r.requester_id === userId ? 'outgoing' : 'incoming',
      since: r.created_at,
    }));
  }
  friendIds(userId) {
    return this.db
      .all(
        `SELECT CASE WHEN requester_id = ? THEN addressee_id ELSE requester_id END AS id
           FROM friendships WHERE status = 'accepted' AND (requester_id = ? OR addressee_id = ?)`,
        userId, userId, userId,
      )
      .map((r) => r.id);
  }

  /** Todos que "enxergam" este usuário: amigos, colegas de sala e conversas privadas. */
  audienceOf(userId) {
    const ids = new Set(this.friendIds(userId));
    for (const r of this.db.all(
      `SELECT DISTINCT m2.user_id AS id FROM server_members m1
         JOIN server_members m2 ON m2.server_id = m1.server_id WHERE m1.user_id = ?`,
      userId,
    )) ids.add(r.id);
    for (const r of this.db.all(
      `SELECT DISTINCT d2.user_id AS id FROM dm_members d1
         JOIN dm_members d2 ON d2.channel_id = d1.channel_id WHERE d1.user_id = ?`,
      userId,
    )) ids.add(r.id);
    ids.delete(userId);
    return [...ids];
  }

  // ---------- salas (servidores) ----------
  serverRow(id) {
    return this.db.get('SELECT * FROM servers WHERE id = ?', id);
  }
  memberRole(serverId, userId) {
    return this.db.get('SELECT role FROM server_members WHERE server_id = ? AND user_id = ?', serverId, userId)?.role ?? null;
  }
  serverMemberIds(serverId) {
    return this.db.all('SELECT user_id FROM server_members WHERE server_id = ?', serverId).map((r) => r.user_id);
  }
  serverMembers(serverId) {
    return this.db
      .all(
        `SELECT sm.role, sm.joined_at, ${USER_COLS} FROM server_members sm
           JOIN users u ON u.id = sm.user_id WHERE sm.server_id = ?
          ORDER BY u.display_name COLLATE NOCASE`,
        serverId,
      )
      .map((r) => ({ user: publicUser(r), role: r.role, joinedAt: r.joined_at }));
  }
  serverChannels(serverId, userId) {
    return this.db
      .all('SELECT * FROM channels WHERE server_id = ? ORDER BY position, created_at', serverId)
      .map((c) => this.serializeChannel(c, userId));
  }
  serializeServer(row, userId) {
    return {
      id: row.id,
      name: row.name,
      iconUrl: row.icon_url ?? null,
      ownerId: row.owner_id,
      inviteCode: row.invite_code,
      createdAt: row.created_at,
      channels: this.serverChannels(row.id, userId),
      members: this.serverMembers(row.id),
    };
  }
  serversOf(userId) {
    return this.db
      .all(
        `SELECT s.* FROM servers s JOIN server_members sm ON sm.server_id = s.id
          WHERE sm.user_id = ? ORDER BY sm.joined_at`,
        userId,
      )
      .map((s) => this.serializeServer(s, userId));
  }
  createServer(ownerId, name) {
    const now = Date.now();
    const id = newId();
    this.db.tx(() => {
      this.db.run('INSERT INTO servers (id, name, owner_id, invite_code, created_at) VALUES (?, ?, ?, ?, ?)', id, name, ownerId, newInviteCode(), now);
      this.db.run('INSERT INTO server_members (server_id, user_id, role, joined_at) VALUES (?, ?, ?, ?)', id, ownerId, 'owner', now);
      this.db.run("INSERT INTO channels (id, server_id, type, name, position, created_at) VALUES (?, ?, 'text', 'geral', 0, ?)", newId(), id, now);
      this.db.run("INSERT INTO channels (id, server_id, type, name, position, created_at) VALUES (?, ?, 'voice', 'Bate-papo', 1, ?)", newId(), id, now);
    });
    return id;
  }

  // ---------- canais ----------
  channelRow(id) {
    return this.db.get('SELECT * FROM channels WHERE id = ?', id);
  }
  lastMessageId(channelId) {
    return this.db.get('SELECT MAX(id) AS id FROM messages WHERE channel_id = ?', channelId)?.id ?? null;
  }
  lastReadId(userId, channelId) {
    return this.db.get('SELECT last_read_id FROM read_states WHERE user_id = ? AND channel_id = ?', userId, channelId)?.last_read_id ?? null;
  }
  serializeChannel(c, userId) {
    const out = {
      id: c.id,
      serverId: c.server_id ?? null,
      type: c.type,
      name: c.name,
      topic: c.topic,
      position: c.position,
      createdAt: c.created_at,
    };
    if (c.type !== 'voice') {
      out.lastMessageId = this.lastMessageId(c.id);
      out.lastReadId = userId ? this.lastReadId(userId, c.id) : null;
    }
    return out;
  }
  dmMemberIds(channelId) {
    return this.db.all('SELECT user_id FROM dm_members WHERE channel_id = ?', channelId).map((r) => r.user_id);
  }
  /** Quem pode ver o canal (e receber eventos dele). */
  channelAudience(c) {
    return c.type === 'dm' ? this.dmMemberIds(c.id) : this.serverMemberIds(c.server_id);
  }
  canAccess(userId, c) {
    if (!c) return false;
    if (c.type === 'dm') return !!this.db.get('SELECT 1 AS ok FROM dm_members WHERE channel_id = ? AND user_id = ?', c.id, userId);
    return this.memberRole(c.server_id, userId) !== null;
  }
  serializeDm(c, userId) {
    const other = this.db.get(
      `SELECT ${USER_COLS} FROM dm_members d JOIN users u ON u.id = d.user_id WHERE d.channel_id = ? AND d.user_id != ?`,
      c.id, userId,
    );
    return { ...this.serializeChannel(c, userId), recipient: publicUser(other) };
  }
  dmsOf(userId) {
    return this.db
      .all('SELECT c.* FROM channels c JOIN dm_members d ON d.channel_id = c.id WHERE d.user_id = ?', userId)
      .map((c) => this.serializeDm(c, userId))
      .sort((a, b) => ((b.lastMessageId ?? b.id) > (a.lastMessageId ?? a.id) ? 1 : -1));
  }
  getOrCreateDm(a, b) {
    const key = [a, b].sort().join(':');
    let c = this.db.get('SELECT * FROM channels WHERE dm_key = ?', key);
    let created = false;
    if (!c) {
      const id = newId();
      this.db.tx(() => {
        this.db.run("INSERT INTO channels (id, type, dm_key, created_at) VALUES (?, 'dm', ?, ?)", id, key, Date.now());
        this.db.run('INSERT INTO dm_members (channel_id, user_id) VALUES (?, ?), (?, ?)', id, a, id, b);
      });
      c = this.channelRow(id);
      created = true;
    }
    return { channel: c, created };
  }

  // ---------- mensagens ----------
  serializeMessage(r) {
    let attachments = [];
    if (r.attachments) {
      try {
        attachments = JSON.parse(r.attachments);
      } catch {
        attachments = [];
      }
    }
    const msg = {
      id: r.id,
      channelId: r.channel_id,
      author: publicUser({
        id: r.author_id,
        username: r.username,
        display_name: r.display_name,
        avatar_url: r.avatar_url,
        accent: r.accent,
        about: r.about,
      }),
      content: r.content,
      attachments,
      kind: r.kind,
      createdAt: r.created_at,
      editedAt: r.edited_at ?? null,
      replyTo: null,
    };
    if (r.reply_to) {
      const p = this.db.get(
        `SELECT m.id AS message_id, m.content, m.attachments, ${USER_COLS} FROM messages m JOIN users u ON u.id = m.author_id WHERE m.id = ?`,
        r.reply_to,
      );
      msg.replyTo = p
        ? { id: p.message_id, author: publicUser(p), content: p.content.slice(0, 200), hasAttachments: !!p.attachments && p.attachments !== '[]' }
        : { id: r.reply_to, deleted: true };
    }
    return msg;
  }
  messageById(id) {
    const r = this.db.get(
      `SELECT m.*, u.username, u.display_name, u.avatar_url, u.accent, u.about
         FROM messages m JOIN users u ON u.id = m.author_id WHERE m.id = ?`,
      id,
    );
    return r ? this.serializeMessage(r) : null;
  }
  listMessages(channelId, { before, after, limit }) {
    const cols = 'm.*, u.username, u.display_name, u.avatar_url, u.accent, u.about';
    let rows;
    if (after) {
      rows = this.db.all(
        `SELECT ${cols} FROM messages m JOIN users u ON u.id = m.author_id
          WHERE m.channel_id = ? AND m.id > ? ORDER BY m.id ASC LIMIT ?`,
        channelId, after, limit,
      );
    } else {
      rows = this.db.all(
        `SELECT ${cols} FROM messages m JOIN users u ON u.id = m.author_id
          WHERE m.channel_id = ? AND m.id < ? ORDER BY m.id DESC LIMIT ?`,
        channelId, before || '~', limit,
      );
      rows.reverse();
    }
    return rows.map((r) => this.serializeMessage(r));
  }
  createMessage({ channelId, authorId, content, attachments, replyTo, kind = 'default' }) {
    const id = newId();
    this.db.run(
      'INSERT INTO messages (id, channel_id, author_id, content, attachments, reply_to, kind, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      id, channelId, authorId, content, attachments?.length ? JSON.stringify(attachments) : null, replyTo ?? null, kind, Date.now(),
    );
    this.markRead(authorId, channelId, id);
    return this.messageById(id);
  }
  markRead(userId, channelId, messageId) {
    this.db.run(
      `INSERT INTO read_states (user_id, channel_id, last_read_id) VALUES (?, ?, ?)
       ON CONFLICT (user_id, channel_id) DO UPDATE SET last_read_id = MAX(last_read_id, excluded.last_read_id)`,
      userId, channelId, messageId,
    );
  }
}
