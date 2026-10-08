import { randomInt, randomUUID } from 'node:crypto';
import { mkdirSync } from 'node:fs';
import { dirname } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import type { Mode } from '../game/engine.js';
import { addXp, matchXp, Outcome, outcomes, xpToNext } from '../progress/xp.js';

export interface User {
  id: string;
  provider: 'google' | 'dev';
  providerSub: string;
  displayName: string;
  avatarUrl?: string;
  /** Arkadaş eklemek için paylaşılan kod, ör. "DD-7K3P9Q" */
  friendCode: string;
  level: number;
  xp: number;
  /** Bir sonraki level için gereken XP */
  xpNext: number;
  diamonds: number;
  games: number;
  wins: number;
  bestScore: number;
}

export interface MatchRecord {
  matchId: string;
  mode: Mode;
  quitter?: number;
  players: { userId: string; score: number; diamonds: number }[];
}

/** Maç sonunda bir oyuncunun kazandıkları */
export interface Progress {
  userId: string;
  outcome: Outcome;
  xpGained: number;
  diamondsGained: number;
  levelBefore: number;
  user: User;
}

/** Kalıcı depolama arayüzü. Şimdilik SQLite; ileride Postgres aynı arayüzü uygular. */
export interface UserStore {
  upsertByProvider(p: Pick<User, 'provider' | 'providerSub' | 'displayName' | 'avatarUrl'>): Promise<User>;
  get(id: string): Promise<User | undefined>;
  findByFriendCode(code: string): Promise<User | undefined>;
  recordMatch(m: MatchRecord): Promise<Progress[]>;
}

const SCHEMA = `
CREATE TABLE IF NOT EXISTS users (
  id TEXT PRIMARY KEY,
  provider TEXT NOT NULL,
  provider_sub TEXT NOT NULL,
  display_name TEXT NOT NULL,
  avatar_url TEXT,
  level INTEGER NOT NULL DEFAULT 1,
  xp INTEGER NOT NULL DEFAULT 0,
  diamonds INTEGER NOT NULL DEFAULT 0,
  games INTEGER NOT NULL DEFAULT 0,
  wins INTEGER NOT NULL DEFAULT 0,
  best_score INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  UNIQUE (provider, provider_sub)
);
CREATE TABLE IF NOT EXISTS matches (
  id TEXT PRIMARY KEY,
  mode TEXT NOT NULL,
  ended_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS match_players (
  match_id TEXT NOT NULL REFERENCES matches(id),
  user_id TEXT NOT NULL REFERENCES users(id),
  score INTEGER NOT NULL,
  diamonds INTEGER NOT NULL,
  xp INTEGER NOT NULL,
  outcome TEXT NOT NULL,
  PRIMARY KEY (match_id, user_id)
);
-- Elmas hareketleri: bakiye değişikliklerinin değiştirilmeyen kaydı
CREATE TABLE IF NOT EXISTS diamond_ledger (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT NOT NULL REFERENCES users(id),
  delta INTEGER NOT NULL,
  reason TEXT NOT NULL,
  ref_id TEXT,
  created_at INTEGER NOT NULL,
  UNIQUE (user_id, reason, ref_id)
);
`;

interface Row {
  id: string;
  provider: 'google' | 'dev';
  provider_sub: string;
  display_name: string;
  avatar_url: string | null;
  friend_code: string;
  level: number;
  xp: number;
  diamonds: number;
  games: number;
  wins: number;
  best_score: number;
}

const toUser = (r: Row): User => ({
  id: r.id,
  provider: r.provider,
  providerSub: r.provider_sub,
  displayName: r.display_name,
  avatarUrl: r.avatar_url ?? undefined,
  friendCode: `DD-${r.friend_code}`,
  level: r.level,
  xp: r.xp,
  xpNext: xpToNext(r.level),
  diamonds: r.diamonds,
  games: r.games,
  wins: r.wins,
  bestScore: r.best_score,
});

/** Karıştırılabilecek karakterler (0/O, 1/I/L) yok */
const CODE_ALPHABET = '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
const randomCode = () => Array.from({ length: 6 }, () => CODE_ALPHABET[randomInt(CODE_ALPHABET.length)]).join('');

/** Kullanıcının yazdığı kodu sadeleştirir: "dd-7k3p9q", "7K3P9Q" → "7K3P9Q" */
export function normalizeFriendCode(code: string): string {
  const c = code.toUpperCase().replace(/[^0-9A-Z]/g, '');
  return c.length === 8 && c.startsWith('DD') ? c.slice(2) : c;
}

export class SqliteUserStore implements UserStore {
  readonly db: DatabaseSync;

  /** `path` ':memory:' olursa testler için geçici veritabanı */
  constructor(path = ':memory:') {
    if (path !== ':memory:') mkdirSync(dirname(path), { recursive: true });
    this.db = new DatabaseSync(path);
    this.db.exec('PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON;');
    this.db.exec(SCHEMA);
    this.migrate();
  }

  /** Eski veritabanlarına sonradan eklenen sütunlar */
  private migrate() {
    const cols = (this.db.prepare('PRAGMA table_info(users)').all() as { name: string }[]).map((c) => c.name);
    if (!cols.includes('friend_code')) {
      this.db.exec('ALTER TABLE users ADD COLUMN friend_code TEXT');
      for (const { id } of this.db.prepare('SELECT id FROM users').all() as { id: string }[]) {
        this.db.prepare('UPDATE users SET friend_code = ? WHERE id = ?').run(this.uniqueCode(), id);
      }
    }
    this.db.exec('CREATE UNIQUE INDEX IF NOT EXISTS users_friend_code ON users(friend_code)');
  }

  private uniqueCode(): string {
    for (;;) {
      const c = randomCode();
      if (!this.db.prepare('SELECT 1 FROM users WHERE friend_code = ?').get(c)) return c;
    }
  }

  async upsertByProvider(p: Pick<User, 'provider' | 'providerSub' | 'displayName' | 'avatarUrl'>): Promise<User> {
    this.db
      .prepare(
        `INSERT INTO users (id, provider, provider_sub, display_name, avatar_url, friend_code, created_at)
         VALUES (?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT (provider, provider_sub) DO UPDATE SET display_name = excluded.display_name, avatar_url = excluded.avatar_url`,
      )
      .run(randomUUID(), p.provider, p.providerSub, p.displayName, p.avatarUrl ?? null, this.uniqueCode(), Date.now());
    const r = this.db.prepare('SELECT * FROM users WHERE provider = ? AND provider_sub = ?').get(p.provider, p.providerSub);
    return toUser(r as unknown as Row);
  }

  async get(id: string): Promise<User | undefined> {
    return this.getSync(id);
  }

  async findByFriendCode(code: string): Promise<User | undefined> {
    const r = this.db.prepare('SELECT * FROM users WHERE friend_code = ?').get(normalizeFriendCode(code));
    return r ? toUser(r as unknown as Row) : undefined;
  }

  private getSync(id: string): User | undefined {
    const r = this.db.prepare('SELECT * FROM users WHERE id = ?').get(id);
    return r ? toUser(r as unknown as Row) : undefined;
  }

  /** Maç sonucunu yazar: XP/level, elmas (defterle), istatistikler. Aynı maç iki kez yazılmaz.
   *  Tamamen senkron çalışır ki işlem (transaction) arasına başka iş girmesin. */
  async recordMatch(m: MatchRecord): Promise<Progress[]> {
    const db = this.db;
    const outs = outcomes(m.mode, m.players.map((p) => p.score), m.quitter);
    const now = Date.now();
    db.exec('BEGIN');
    try {
      const ins = db.prepare('INSERT OR IGNORE INTO matches (id, mode, ended_at) VALUES (?, ?, ?)').run(m.matchId, m.mode, now);
      if (ins.changes === 0) {
        db.exec('ROLLBACK');
        return [];
      }
      const result: Progress[] = [];
      for (const [i, p] of m.players.entries()) {
        const before = this.getSync(p.userId)!;
        const outcome = outs[i];
        const xpGained = matchXp(p.score, outcome);
        const next = addXp(before.level, before.xp, xpGained);
        db.prepare(
          `UPDATE users SET level = ?, xp = ?, diamonds = diamonds + ?, games = games + 1,
             wins = wins + ?, best_score = MAX(best_score, ?) WHERE id = ?`,
        ).run(next.level, next.xp, p.diamonds, outcome === 'win' ? 1 : 0, p.score, p.userId);
        db.prepare(
          'INSERT INTO match_players (match_id, user_id, score, diamonds, xp, outcome) VALUES (?, ?, ?, ?, ?, ?)',
        ).run(m.matchId, p.userId, p.score, p.diamonds, xpGained, outcome);
        if (p.diamonds > 0) {
          db.prepare('INSERT INTO diamond_ledger (user_id, delta, reason, ref_id, created_at) VALUES (?, ?, ?, ?, ?)').run(
            p.userId,
            p.diamonds,
            'match',
            m.matchId,
            now,
          );
        }
        result.push({
          userId: p.userId,
          outcome,
          xpGained,
          diamondsGained: p.diamonds,
          levelBefore: before.level,
          user: this.getSync(p.userId)!,
        });
      }
      db.exec('COMMIT');
      return result;
    } catch (e) {
      db.exec('ROLLBACK');
      throw e;
    }
  }

  close() {
    this.db.close();
  }
}
