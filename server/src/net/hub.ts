import type { Mode } from '../game/engine.js';
import type { Progress, User } from '../auth/users.js';
import { Match, MatchResult, Send } from '../match/match.js';
import { Matchmaker } from '../match/matchmaker.js';

const MODES = new Set<Mode>(['versus', 'coop']);

export interface HubOptions {
  diamondPermille?: number;
  /** Maç sonucunu kalıcı kaydeder; dönen ilerleme oyunculara `progress` olarak iletilir */
  onMatchEnd?: (r: MatchResult) => Promise<Progress[] | void> | void;
}

/** Bağlı oyuncuları, eşleştiriciyi ve aktif maçları bir araya getirir. */
export class Hub {
  private conns = new Map<string, { user: User; send: Send }>();
  private matchByUser = new Map<string, Match>();
  private pairTimer?: NodeJS.Timeout;

  constructor(
    readonly matchmaker = new Matchmaker(),
    private readonly opts: HubOptions = {},
  ) {}

  startPairing(intervalMs = 1000) {
    this.pairTimer = setInterval(() => this.runPairing(), intervalMs);
  }

  stop() {
    clearInterval(this.pairTimer);
  }

  runPairing() {
    for (const [a, b] of this.matchmaker.pair()) this.startMatch(a.mode, a.user, b.user);
  }

  connect(user: User, send: Send) {
    // Aynı hesapla ikinci bağlantı gelirse eskisini düşür
    const prev = this.conns.get(user.id);
    if (prev) prev.send({ t: 'error', code: 'replaced', msg: 'Başka bir cihazdan bağlanıldı' });
    this.conns.set(user.id, { user, send });
    send({ t: 'hello', user });
    this.matchByUser.get(user.id)?.reconnect(user.id, send);
  }

  disconnect(user: User, send: Send) {
    const cur = this.conns.get(user.id);
    if (cur?.send !== send) return; // zaten yeni bağlantıyla değiştirildi
    this.conns.delete(user.id);
    this.matchmaker.remove(user.id);
    this.matchByUser.get(user.id)?.disconnect(user.id);
  }

  handle(user: User, msg: any) {
    const send = this.conns.get(user.id)?.send;
    if (!send || typeof msg !== 'object' || msg === null) return;
    const match = this.matchByUser.get(user.id);
    const err = (code: string, m: string) => send({ t: 'error', code, msg: m });

    switch (msg.t) {
      case 'ping':
        return send({ t: 'pong' });
      case 'input':
        return match?.input(user.id, Number(msg.seq) || 0, String(msg.a));
      case 'leave':
        this.matchmaker.remove(user.id);
        return match?.leave(user.id);
      case 'queue':
      case 'createRoom':
      case 'joinRoom': {
        if (match) return err('in_match', 'Zaten bir maçtasın');
        if (msg.t === 'joinRoom') {
          const room = this.matchmaker.takeRoom(String(msg.code ?? ''), user.id);
          if (!room) return err('room_not_found', 'Oda bulunamadı');
          if (!this.conns.has(room.host.id)) return err('room_not_found', 'Oda sahibi çevrimdışı');
          this.matchmaker.remove(user.id);
          return this.startMatch(room.mode, room.host, user);
        }
        if (!MODES.has(msg.mode)) return err('bad_mode', 'Geçersiz mod');
        if (msg.t === 'queue') {
          this.matchmaker.enqueue(user, msg.mode);
          return send({ t: 'queued', mode: msg.mode });
        }
        const room = this.matchmaker.createRoom(user, msg.mode);
        return send({ t: 'roomCreated', code: room.code, mode: room.mode });
      }
      case 'cancelQueue':
        return this.matchmaker.remove(user.id);
      default:
        return err('unknown', `Bilinmeyen mesaj: ${msg.t}`);
    }
  }

  private async afterMatch(r: MatchResult) {
    try {
      const progress = await this.opts.onMatchEnd?.(r);
      for (const p of progress ?? []) {
        const conn = this.conns.get(p.userId);
        if (!conn) continue;
        Object.assign(conn.user, p.user); // eşleştirme güncel level'ı kullansın
        conn.send({ t: 'progress', ...p });
      }
    } catch (e) {
      console.error('maç sonucu kaydedilemedi', e);
    }
  }

  private startMatch(mode: Mode, a: User, b: User) {
    const ca = this.conns.get(a.id);
    const cb = this.conns.get(b.id);
    if (!ca || !cb) return;
    const match = new Match(
      mode,
      ca,
      cb,
      (r) => {
        for (const id of match.userIds) this.matchByUser.delete(id);
        void this.afterMatch(r);
      },
      { diamondPermille: this.opts.diamondPermille },
    );
    this.matchByUser.set(a.id, match);
    this.matchByUser.set(b.id, match);
    match.start();
  }
}
