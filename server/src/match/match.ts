import { randomInt } from 'node:crypto';
import { Action, Game, LockEvent, Mode, Player } from '../game/engine.js';
import type { User } from '../auth/users.js';

export type Send = (msg: object) => void;

export const TICK_MS = 50;
export const RECONNECT_GRACE_MS = 15_000;
const ACTIONS = new Set<Action>(['L', 'R', 'CW', 'CCW', 'SD', 'HD']);

interface Slot {
  user: User;
  send: Send | null;
  disconnectedAt?: number;
}

export interface MatchResult {
  matchId: string;
  mode: Mode;
  reason: 'topout' | 'abandon' | 'leave';
  /** Maçı terk eden / dönmeyen oyuncu */
  quitter?: Player;
  players: { userId: string; score: number; diamonds: number }[];
}

let matchCounter = 0;

/** Sunucu yetkili tek bir maç. Zamanlayıcıyı kendisi yönetir. */
export class Match {
  readonly id = `m${Date.now().toString(36)}${(matchCounter++).toString(36)}`;
  readonly game: Game;
  private readonly slots: [Slot, Slot];
  private timer?: NodeJS.Timeout;
  private lastPieceKey = '';
  private finished = false;
  private readonly now: () => number;

  constructor(
    readonly mode: Mode,
    a: { user: User; send: Send },
    b: { user: User; send: Send },
    private readonly onEnd: (r: MatchResult) => void,
    opts: { seed?: number; diamondPermille?: number; now?: () => number } = {},
  ) {
    this.game = new Game(opts.seed ?? randomInt(2 ** 31), { mode, diamondPermille: opts.diamondPermille });
    this.now = opts.now ?? Date.now;
    // Kimin önce başlayacağı rastgele
    this.slots = randomInt(2) === 0 ? [{ ...a }, { ...b }] : [{ ...b }, { ...a }];
  }

  get userIds(): string[] {
    return this.slots.map((s) => s.user.id);
  }

  start() {
    this.slots.forEach((_, i) => this.sendStart(i as Player));
    this.lastPieceKey = this.pieceKey();
    this.timer = setInterval(() => this.tick(TICK_MS), TICK_MS);
  }

  input(userId: string, seq: number, a: string) {
    const p = this.playerOf(userId);
    if (p === undefined || this.finished) return;
    if (!ACTIONS.has(a as Action)) return this.slots[p].send?.({ t: 'error', code: 'bad_action', msg: a });
    const res = this.game.input(p, a as Action);
    this.slots[p].send?.({ t: 'ack', seq, ok: res.ok, piece: this.game.piece });
    if (res.lock) this.afterLock(res.lock);
    else if (res.ok) this.broadcastPieceIfMoved();
  }

  disconnect(userId: string) {
    const p = this.playerOf(userId);
    if (p === undefined || this.finished) return;
    this.slots[p].send = null;
    this.slots[p].disconnectedAt = this.now();
    this.slots[1 - p].send?.({ t: 'opponent', connected: false });
  }

  reconnect(userId: string, send: Send) {
    const p = this.playerOf(userId);
    if (p === undefined || this.finished) return;
    this.slots[p].send = send;
    this.slots[p].disconnectedAt = undefined;
    this.sendStart(p);
    this.slots[1 - p].send?.({ t: 'opponent', connected: true });
  }

  leave(userId: string) {
    const p = this.playerOf(userId);
    if (p === undefined) return;
    this.finish('leave', p);
  }

  /** Testler için zamanlayıcı olmadan ilerletme. */
  tick(ms: number) {
    if (this.finished) return;
    for (const [i, s] of this.slots.entries()) {
      if (s.disconnectedAt !== undefined && this.now() - s.disconnectedAt >= RECONNECT_GRACE_MS) {
        return this.finish('abandon', i as Player);
      }
    }
    const lock = this.game.advance(ms);
    if (lock) this.afterLock(lock);
    else this.broadcastPieceIfMoved();
  }

  private afterLock(lock: LockEvent) {
    this.lastPieceKey = this.pieceKey();
    this.broadcast({ t: 'locked', state: this.state(), lock });
    if (this.game.over) this.finish('topout');
  }

  private finish(reason: MatchResult['reason'], quitter?: Player) {
    if (this.finished) return;
    this.finished = true;
    clearInterval(this.timer);
    const rewards = this.game.finalRewards();
    // Terk eden oyuncu rekabette ödül alamaz
    if (quitter !== undefined && this.mode === 'versus') rewards[quitter] = { score: 0, diamonds: 0 };
    this.slots.forEach((s, i) =>
      s.send?.({
        t: 'gameOver',
        reason,
        quitter,
        you: i,
        rewards,
        scores: this.game.scores,
        diamonds: this.game.diamonds,
      }),
    );
    this.onEnd({
      matchId: this.id,
      mode: this.mode,
      reason,
      quitter,
      players: this.slots.map((s, i) => ({ userId: s.user.id, ...rewards[i] })),
    });
  }

  private sendStart(p: Player) {
    this.slots[p].send?.({
      t: 'matchStart',
      matchId: this.id,
      mode: this.mode,
      you: p,
      players: this.slots.map((s) => ({ id: s.user.id, name: s.user.displayName, avatarUrl: s.user.avatarUrl, level: s.user.level })),
      state: this.state(),
    });
  }

  private broadcastPieceIfMoved() {
    const key = this.pieceKey();
    if (key === this.lastPieceKey) return;
    this.lastPieceKey = key;
    this.broadcast({ t: 'piece', piece: this.game.piece, idx: this.game.pieceIndex });
  }

  private pieceKey() {
    const p = this.game.piece;
    return `${this.game.pieceIndex}:${p.x}:${p.y}:${p.rot}`;
  }

  private state() {
    const g = this.game;
    return {
      board: g.boardString(),
      gems: g.gemString(),
      piece: g.piece,
      idx: g.pieceIndex,
      active: g.activePlayer,
      queue: g.queue.slice(0, 5),
      scores: g.scores,
      diamonds: g.diamonds,
      combos: g.combos,
      lines: g.lines,
      gravityMs: g.gravityMs,
    };
  }

  private broadcast(msg: object) {
    for (const s of this.slots) s.send?.(msg);
  }

  private playerOf(userId: string): Player | undefined {
    const i = this.slots.findIndex((s) => s.user.id === userId);
    return i < 0 ? undefined : (i as Player);
  }
}
