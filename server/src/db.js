// Banco de dados SQLite embutido no Node (node:sqlite) — sem dependências nativas.
import { DatabaseSync } from 'node:sqlite';
import { SCHEMA, migrateSchema } from './schema.js';

export { newId, newInviteCode } from './ids.js';

const PRAGMAS = `
PRAGMA journal_mode = WAL;
PRAGMA foreign_keys = ON;
PRAGMA busy_timeout = 5000;
`;

export function openDb(file) {
  const db = new DatabaseSync(file);
  db.exec(PRAGMAS + SCHEMA);
  migrateSchema({ all: (sql) => db.prepare(sql).all(), exec: (sql) => db.exec(sql) });
  const cache = new Map();
  const prep = (sql) => {
    let s = cache.get(sql);
    if (!s) {
      s = db.prepare(sql);
      cache.set(sql, s);
    }
    return s;
  };
  return {
    raw: db,
    get: (sql, ...p) => prep(sql).get(...p),
    all: (sql, ...p) => prep(sql).all(...p),
    run: (sql, ...p) => prep(sql).run(...p),
    tx(fn) {
      db.exec('BEGIN');
      try {
        const r = fn();
        db.exec('COMMIT');
        return r;
      } catch (e) {
        db.exec('ROLLBACK');
        throw e;
      }
    },
    close: () => db.close(),
  };
}
