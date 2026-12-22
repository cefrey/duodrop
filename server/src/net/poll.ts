import { randomBytes } from 'node:crypto';
import type { User } from '../auth/users.js';
import type { Send } from '../match/match.js';

/** Bekleyen mesaj yoksa yoklama en fazla bu kadar bekletilir */
export const POLL_WAIT_MS = 20_000;
/** Açık yoklama olmadan bu kadar süre geçerse istemci gitmiş sayılır */
export const POLL_IDLE_MS = 15_000;
/** Mesajlar gelince yoklamayı hemen değil, bu kadar bekleyip toplu döner */
const BATCH_MS = 10;
const MAX_QUEUE = 500;

/** Bağlantı açılınca dönen alıcı ve kapanış: WebSocket ile aynı arayüz */
export interface PollHooks {
  connect(user: User, send: Send, close: () => void): (raw: unknown) => void;
  disconnect(user: User, send: Send): void;
}

interface Conn {
  user: User;
  send: Send;
  receive: (raw: unknown) => void;
  queue: object[];
  waiter?: (msgs: object[] | null) => void;
  flushTimer?: NodeJS.Timeout;
  lastSeen: number;
  closed: boolean;
}

/**
 * WebSocket'in geçmediği ortamlar (paylaşımlı hosting) için HTTP uzun yoklama bağlantısı.
 * open → sid; poll: biriken sunucu mesajlarını döner (yoksa bekler); send: istemci mesajlarını iletir.
 * Hub tarafında bir WebSocket bağlantısıyla aynı görünür.
 */
export class PollTransport {
  private conns = new Map<string, Conn>();
  private sweepTimer: NodeJS.Timeout;

  constructor(
    private readonly hooks: PollHooks,
    private readonly now: () => number = Date.now,
  ) {
    this.sweepTimer = setInterval(() => this.sweep(), 5_000);
  }

  open(user: User): string {
    const sid = randomBytes(24).toString('base64url');
    const conn: Conn = { user, send: () => {}, receive: () => {}, queue: [], lastSeen: this.now(), closed: false };
    conn.send = (m) => this.push(conn, m);
    this.conns.set(sid, conn);
    conn.receive = this.hooks.connect(user, conn.send, () => this.close(sid, conn));
    return sid;
  }

  /** Biriken mesajları döner; bağlantı yoksa / kapandıysa ve mesaj kalmadıysa null */
  poll(sid: string): Promise<object[] | null> {
    const conn = this.conns.get(sid);
    if (!conn) return Promise.resolve(null);
    conn.lastSeen = this.now();
    conn.waiter?.([]); // aynı anda tek yoklama: eskisi boş döner
    if (conn.queue.length || conn.closed) return Promise.resolve(this.drain(sid, conn));
    return new Promise((resolve) => {
      const timer = setTimeout(() => finish(this.drain(sid, conn)), POLL_WAIT_MS);
      const finish = (msgs: object[] | null) => {
        clearTimeout(timer);
        if (conn.waiter === finish) conn.waiter = undefined;
        conn.lastSeen = this.now();
        resolve(msgs);
      };
      conn.waiter = finish;
    });
  }

  /** İstemci mesajlarını iletir; bağlantı yoksa false */
  send(sid: string, msgs: unknown[]): boolean {
    const conn = this.conns.get(sid);
    if (!conn || conn.closed) return false;
    conn.lastSeen = this.now();
    for (const m of msgs) conn.receive(m);
    return true;
  }

  stop() {
    clearInterval(this.sweepTimer);
    for (const c of this.conns.values()) {
      clearTimeout(c.flushTimer);
      c.waiter?.(null);
    }
    this.conns.clear();
  }

  /** Testler için: zamanlayıcıyı beklemeden kopmuş bağlantıları temizler */
  sweep() {
    const t = this.now();
    for (const [sid, c] of this.conns) {
      if (c.waiter || t - c.lastSeen < POLL_IDLE_MS) continue;
      if (c.closed) this.conns.delete(sid); // kapanış mesajlarını almaya hiç gelmedi
      else this.close(sid, c);
    }
  }

  private push(conn: Conn, m: object) {
    if (conn.closed) return;
    conn.queue.push(m);
    if (conn.queue.length > MAX_QUEUE) conn.queue.splice(0, conn.queue.length - MAX_QUEUE);
    if (conn.waiter && !conn.flushTimer) {
      conn.flushTimer = setTimeout(() => {
        conn.flushTimer = undefined;
        conn.waiter?.(conn.queue.splice(0));
      }, BATCH_MS);
    }
  }

  private drain(sid: string, conn: Conn): object[] | null {
    const msgs = conn.queue.splice(0);
    if (conn.closed && msgs.length === 0) {
      this.conns.delete(sid);
      return null;
    }
    return msgs;
  }

  private close(sid: string, conn: Conn) {
    if (conn.closed) return;
    conn.closed = true;
    this.hooks.disconnect(conn.user, conn.send);
    // Kapanış mesajlarını (ör. 'replaced') son yoklama taşır; bekleyen yoklama yoksa kayıt silinir
    if (conn.waiter) conn.waiter(conn.queue.splice(0));
    else if (conn.queue.length === 0) this.conns.delete(sid);
  }
}
