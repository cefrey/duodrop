import type { DatabaseSync } from 'node:sqlite';

/** Bakan kullanıcıya göre başka biriyle ilişkisi */
export type Relation = 'friends' | 'outgoing' | 'incoming' | 'blocked' | 'none';

/** Arkadaş listelerinde gösterilen herkese açık profil */
export interface PublicUser {
  id: string;
  name: string;
  level: number;
}

export type RequestResult = 'sent' | 'accepted' | 'already' | 'blocked' | 'self' | 'limit';

/** Bir kullanıcının en fazla arkadaş + bekleyen istek sayısı */
export const MAX_FRIENDS = 200;

const SCHEMA = `
-- Her çift tek satır: user_a < user_b. requester isteği gönderen.
CREATE TABLE IF NOT EXISTS friendships (
  user_a TEXT NOT NULL REFERENCES users(id),
  user_b TEXT NOT NULL REFERENCES users(id),
  requester TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('pending', 'accepted')),
  created_at INTEGER NOT NULL,
  PRIMARY KEY (user_a, user_b)
);
CREATE INDEX IF NOT EXISTS friendships_b ON friendships(user_b);
CREATE TABLE IF NOT EXISTS blocks (
  blocker TEXT NOT NULL REFERENCES users(id),
  blocked TEXT NOT NULL REFERENCES users(id),
  created_at INTEGER NOT NULL,
  PRIMARY KEY (blocker, blocked)
);
`;

const pair = (x: string, y: string): [string, string] => (x < y ? [x, y] : [y, x]);

interface FriendRow {
  other: string;
  requester: string;
  status: 'pending' | 'accepted';
  name: string;
  level: number;
}

export class FriendStore {
  constructor(private readonly db: DatabaseSync) {
    db.exec(SCHEMA);
  }

  relation(me: string, other: string): Relation {
    if (this.isBlocked(me, other)) return 'blocked';
    const [a, b] = pair(me, other);
    const r = this.db.prepare('SELECT requester, status FROM friendships WHERE user_a = ? AND user_b = ?').get(a, b) as
      | { requester: string; status: string }
      | undefined;
    if (!r) return 'none';
    if (r.status === 'accepted') return 'friends';
    return r.requester === me ? 'outgoing' : 'incoming';
  }

  /** İstek gönderir. Karşı taraf zaten istek göndermişse doğrudan arkadaş olunur. */
  request(from: string, to: string): RequestResult {
    if (from === to) return 'self';
    const rel = this.relation(from, to);
    if (rel === 'blocked') return 'blocked';
    if (rel === 'friends' || rel === 'outgoing') return 'already';
    if (rel === 'incoming') {
      this.respond(from, to, true);
      return 'accepted';
    }
    if (this.count(from) >= MAX_FRIENDS) return 'limit';
    const [a, b] = pair(from, to);
    this.db
      .prepare('INSERT INTO friendships (user_a, user_b, requester, status, created_at) VALUES (?, ?, ?, ?, ?)')
      .run(a, b, from, 'pending', Date.now());
    return 'sent';
  }

  /** `me`, `from`'un isteğini kabul/ret eder. İstek yoksa false. */
  respond(me: string, from: string, accept: boolean): boolean {
    if (this.relation(me, from) !== 'incoming') return false;
    const [a, b] = pair(me, from);
    if (accept) this.db.prepare("UPDATE friendships SET status = 'accepted' WHERE user_a = ? AND user_b = ?").run(a, b);
    else this.remove(me, from);
    return true;
  }

  /** Arkadaşlıktan çıkarır veya bekleyen isteği geri çeker */
  remove(me: string, other: string) {
    const [a, b] = pair(me, other);
    this.db.prepare('DELETE FROM friendships WHERE user_a = ? AND user_b = ?').run(a, b);
  }

  block(me: string, other: string) {
    if (me === other) return;
    this.remove(me, other);
    this.db.prepare('INSERT OR IGNORE INTO blocks (blocker, blocked, created_at) VALUES (?, ?, ?)').run(me, other, Date.now());
  }

  unblock(me: string, other: string) {
    this.db.prepare('DELETE FROM blocks WHERE blocker = ? AND blocked = ?').run(me, other);
  }

  /** İki yönden biri engellediyse true */
  isBlocked(x: string, y: string): boolean {
    return !!this.db
      .prepare('SELECT 1 FROM blocks WHERE (blocker = ? AND blocked = ?) OR (blocker = ? AND blocked = ?)')
      .get(x, y, y, x);
  }

  list(me: string): { friends: PublicUser[]; incoming: PublicUser[]; outgoing: PublicUser[] } {
    const rows = this.db
      .prepare(
        `SELECT CASE WHEN f.user_a = ? THEN f.user_b ELSE f.user_a END AS other, f.requester, f.status,
                u.display_name AS name, u.level
         FROM friendships f JOIN users u ON u.id = CASE WHEN f.user_a = ? THEN f.user_b ELSE f.user_a END
         WHERE f.user_a = ? OR f.user_b = ?
         ORDER BY u.display_name COLLATE NOCASE`,
      )
      .all(me, me, me, me) as unknown as FriendRow[];
    const pub = (r: FriendRow): PublicUser => ({ id: r.other, name: r.name, level: r.level });
    return {
      friends: rows.filter((r) => r.status === 'accepted').map(pub),
      incoming: rows.filter((r) => r.status === 'pending' && r.requester !== me).map(pub),
      outgoing: rows.filter((r) => r.status === 'pending' && r.requester === me).map(pub),
    };
  }

  /** Kabul edilmiş arkadaşların kimlikleri (çevrimiçi durumunu bildirmek için) */
  friendIds(me: string): string[] {
    return (
      this.db
        .prepare(
          `SELECT CASE WHEN user_a = ? THEN user_b ELSE user_a END AS id FROM friendships
           WHERE (user_a = ? OR user_b = ?) AND status = 'accepted'`,
        )
        .all(me, me, me) as { id: string }[]
    ).map((r) => r.id);
  }

  /** Son maçlarda karşılaşılan oyuncular (en yeni önce), ilişki durumuyla */
  recent(me: string, limit = 10): (PublicUser & { relation: Relation })[] {
    const rows = this.db
      .prepare(
        `SELECT u.id, u.display_name AS name, u.level, MAX(m.ended_at) AS last
         FROM match_players mine
         JOIN match_players opp ON opp.match_id = mine.match_id AND opp.user_id != mine.user_id
         JOIN matches m ON m.id = mine.match_id
         JOIN users u ON u.id = opp.user_id
         WHERE mine.user_id = ?
         GROUP BY u.id ORDER BY last DESC LIMIT ?`,
      )
      .all(me, limit) as unknown as PublicUser[];
    return rows
      .map((r) => ({ id: r.id, name: r.name, level: r.level, relation: this.relation(me, r.id) }))
      .filter((r) => r.relation !== 'blocked');
  }

  private count(me: string): number {
    const r = this.db.prepare('SELECT COUNT(*) AS n FROM friendships WHERE user_a = ? OR user_b = ?').get(me, me) as {
      n: number;
    };
    return r.n;
  }
}
