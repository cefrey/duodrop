import { randomInt } from 'node:crypto';
import type { Mode } from '../game/engine.js';
import type { User } from '../auth/users.js';

// Karışabilecek karakterler (0/O, 1/I) çıkarıldı
const CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const ROOM_TTL_MS = 10 * 60_000;

export interface QueueEntry {
  user: User;
  mode: Mode;
  since: number;
}

export interface PrivateRoom {
  code: string;
  host: User;
  mode: Mode;
  createdAt: number;
}

/** Bekleme süresine göre kabul edilen level farkı: ±2, her 5 sn'de +2, 30 sn sonra sınırsız. */
export function levelWindow(waitMs: number): number {
  if (waitMs >= 30_000) return Infinity;
  return 2 + Math.floor(waitMs / 5_000) * 2;
}

export class Matchmaker {
  private queue: QueueEntry[] = [];
  private rooms = new Map<string, PrivateRoom>();

  constructor(private readonly now: () => number = Date.now) {}

  enqueue(user: User, mode: Mode) {
    this.remove(user.id);
    this.queue.push({ user, mode, since: this.now() });
  }

  /** Kullanıcıyı kuyruktan ve sahip olduğu odalardan çıkarır. */
  remove(userId: string) {
    this.queue = this.queue.filter((e) => e.user.id !== userId);
    for (const [code, r] of this.rooms) if (r.host.id === userId) this.rooms.delete(code);
  }

  isQueued(userId: string) {
    return this.queue.some((e) => e.user.id === userId);
  }

  /** Eşleşebilen çiftleri kuyruktan çıkarıp döner. Her saniye çağrılır. */
  pair(): [QueueEntry, QueueEntry][] {
    const now = this.now();
    const pairs: [QueueEntry, QueueEntry][] = [];
    const taken = new Set<QueueEntry>();
    const byAge = [...this.queue].sort((a, b) => a.since - b.since);
    for (const a of byAge) {
      if (taken.has(a)) continue;
      let best: QueueEntry | undefined;
      let bestDiff = Infinity;
      for (const b of byAge) {
        if (b === a || taken.has(b) || b.mode !== a.mode) continue;
        const diff = Math.abs(a.user.level - b.user.level);
        // En uzun bekleyenin (en geniş) penceresi esas alınır: uzun bekleyen, yeni gelenle de eşleşebilsin
        const window = levelWindow(now - Math.min(a.since, b.since));
        if (diff <= window && diff < bestDiff) {
          best = b;
          bestDiff = diff;
        }
      }
      if (best) {
        taken.add(a).add(best);
        pairs.push([a, best]);
      }
    }
    this.queue = this.queue.filter((e) => !taken.has(e));
    return pairs;
  }

  createRoom(host: User, mode: Mode): PrivateRoom {
    this.remove(host.id);
    this.expireRooms();
    let code: string;
    do {
      code = Array.from({ length: 6 }, () => CODE_ALPHABET[randomInt(CODE_ALPHABET.length)]).join('');
    } while (this.rooms.has(code));
    const room = { code, host, mode, createdAt: this.now() };
    this.rooms.set(code, room);
    return room;
  }

  /** Odayı tüketir; bulunamazsa undefined. */
  takeRoom(code: string, joinerId: string): PrivateRoom | undefined {
    this.expireRooms();
    const room = this.rooms.get(code.toUpperCase());
    if (!room || room.host.id === joinerId) return undefined;
    this.rooms.delete(room.code);
    return room;
  }

  private expireRooms() {
    const now = this.now();
    for (const [code, r] of this.rooms) if (now - r.createdAt > ROOM_TTL_MS) this.rooms.delete(code);
  }
}
