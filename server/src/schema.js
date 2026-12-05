// Tabelas do banco do Papo (SQLite). Usadas pelo servidor Node (node:sqlite) e pela
// versão Cloudflare (SQLite dos Durable Objects).
export const SCHEMA = `
CREATE TABLE IF NOT EXISTS users (
  id            TEXT PRIMARY KEY,
  username      TEXT NOT NULL UNIQUE COLLATE NOCASE,
  display_name  TEXT NOT NULL,
  password_hash TEXT NOT NULL,
  avatar_url    TEXT,
  accent        INTEGER NOT NULL DEFAULT 0,
  about         TEXT NOT NULL DEFAULT '',
  status_pref   TEXT NOT NULL DEFAULT 'online',
  created_at    INTEGER NOT NULL,
  email         TEXT,
  pwd_changed_at INTEGER NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS friendships (
  requester_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  addressee_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  status       TEXT NOT NULL CHECK (status IN ('pending','accepted')),
  created_at   INTEGER NOT NULL,
  PRIMARY KEY (requester_id, addressee_id)
);
CREATE INDEX IF NOT EXISTS friendships_addressee ON friendships(addressee_id);

CREATE TABLE IF NOT EXISTS servers (
  id          TEXT PRIMARY KEY,
  name        TEXT NOT NULL,
  icon_url    TEXT,
  owner_id    TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  invite_code TEXT NOT NULL UNIQUE,
  created_at  INTEGER NOT NULL
);

CREATE TABLE IF NOT EXISTS server_members (
  server_id TEXT NOT NULL REFERENCES servers(id) ON DELETE CASCADE,
  user_id   TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role      TEXT NOT NULL DEFAULT 'member',
  joined_at INTEGER NOT NULL,
  PRIMARY KEY (server_id, user_id)
);
CREATE INDEX IF NOT EXISTS server_members_user ON server_members(user_id);

CREATE TABLE IF NOT EXISTS channels (
  id         TEXT PRIMARY KEY,
  server_id  TEXT REFERENCES servers(id) ON DELETE CASCADE,
  type       TEXT NOT NULL CHECK (type IN ('text','voice','dm')),
  name       TEXT NOT NULL DEFAULT '',
  topic      TEXT NOT NULL DEFAULT '',
  position   INTEGER NOT NULL DEFAULT 0,
  dm_key     TEXT UNIQUE,
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS channels_server ON channels(server_id);

CREATE TABLE IF NOT EXISTS dm_members (
  channel_id TEXT NOT NULL REFERENCES channels(id) ON DELETE CASCADE,
  user_id    TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  PRIMARY KEY (channel_id, user_id)
);
CREATE INDEX IF NOT EXISTS dm_members_user ON dm_members(user_id);

CREATE TABLE IF NOT EXISTS messages (
  id          TEXT PRIMARY KEY,
  channel_id  TEXT NOT NULL REFERENCES channels(id) ON DELETE CASCADE,
  author_id   TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  content     TEXT NOT NULL DEFAULT '',
  attachments TEXT,
  reply_to    TEXT,
  kind        TEXT NOT NULL DEFAULT 'default',
  created_at  INTEGER NOT NULL,
  edited_at   INTEGER
);
CREATE INDEX IF NOT EXISTS messages_channel ON messages(channel_id, id);

CREATE TABLE IF NOT EXISTS read_states (
  user_id      TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  channel_id   TEXT NOT NULL REFERENCES channels(id) ON DELETE CASCADE,
  last_read_id TEXT NOT NULL,
  PRIMARY KEY (user_id, channel_id)
);

-- Aparelhos conectados: cada login vira uma sessão, que dá para ver e desconectar.
CREATE TABLE IF NOT EXISTS sessions (
  id           TEXT PRIMARY KEY,
  user_id      TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  device       TEXT NOT NULL DEFAULT '',
  place        TEXT NOT NULL DEFAULT '',
  created_at   INTEGER NOT NULL,
  last_seen_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS sessions_user ON sessions(user_id);

-- Códigos mandados por e-mail (confirmar e-mail, entrar com verificação em 2 etapas,
-- esqueci a senha). Um por usuário e finalidade; guarda só o hash do código.
CREATE TABLE IF NOT EXISTS auth_codes (
  user_id      TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  purpose      TEXT NOT NULL,
  code_hash    TEXT NOT NULL,
  expires_at   INTEGER NOT NULL,
  attempts     INTEGER NOT NULL DEFAULT 0,
  sent_count   INTEGER NOT NULL DEFAULT 0,
  window_start INTEGER NOT NULL,
  PRIMARY KEY (user_id, purpose)
);

-- (Antigo) códigos de "esqueci a senha". Hoje ficam em auth_codes.
CREATE TABLE IF NOT EXISTS password_resets (
  user_id      TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  code_hash    TEXT NOT NULL,
  expires_at   INTEGER NOT NULL,
  attempts     INTEGER NOT NULL DEFAULT 0,
  sent_count   INTEGER NOT NULL DEFAULT 0,
  window_start INTEGER NOT NULL
);
`;

// Colunas que entraram depois da primeira versão: bancos antigos ganham elas aqui.
const ADDED_USER_COLUMNS = [
  ['email', 'TEXT'],
  ['pwd_changed_at', 'INTEGER NOT NULL DEFAULT 0'],
  // Segurança (1.3): e-mail confirmado, verificação em 2 etapas e aparelhos.
  ['email_verified_at', 'INTEGER'],
  ['two_factor', 'TEXT'], // null, 'totp' (app autenticador) ou 'email'
  ['totp_secret', 'TEXT'], // cifrado
  ['totp_pending', 'TEXT'], // cifrado, enquanto a pessoa configura o app
  ['totp_last_step', 'INTEGER NOT NULL DEFAULT 0'],
  ['backup_codes', 'TEXT'], // JSON com os hashes dos códigos de recuperação
  ['login_alerts', 'INTEGER NOT NULL DEFAULT 1'],
  // Sessões antigas (de antes da lista de aparelhos) valem só enquanto for 0.
  ['sessions_epoch', 'INTEGER NOT NULL DEFAULT 0'],
  // Perfil (1.5): capa (imagem) e a segunda cor da capa (null = automática).
  ['banner_url', 'TEXT'],
  ['accent2', 'INTEGER'],
];

/**
 * Atualiza um banco antigo para o formato atual. Rode depois do SCHEMA.
 * db = { all(sql) -> linhas, exec(sql) }
 */
export function migrateSchema(db) {
  const have = new Set(db.all('PRAGMA table_info(users)').map((c) => c.name));
  for (const [name, type] of ADDED_USER_COLUMNS) {
    if (!have.has(name)) db.exec(`ALTER TABLE users ADD COLUMN ${name} ${type}`);
  }
  db.exec('CREATE UNIQUE INDEX IF NOT EXISTS users_email ON users(email COLLATE NOCASE) WHERE email IS NOT NULL');
}
