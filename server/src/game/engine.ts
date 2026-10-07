import { PIECE_TYPES, PieceType, cellsOf, gemCellOf, kicksFor } from './pieces.js';
import { Rng } from './rng.js';

export const WIDTH = 11; // 11×20 görünür alan (klasik 10×20'den bilinçli olarak farklı)
export const HEIGHT = 22; // üstteki 2 satır gizli
export const HIDDEN_ROWS = 2;
/** Parçaların doğduğu sütun: 3 genişlikli parçalar tam ortaya gelir */
const SPAWN_X = Math.floor((WIDTH - 3) / 2);
const LINE_POINTS = [0, 10, 30, 60, 100];
/** Kombo çarpanı 2^(kombo-1); bu komboda tavan yapar (x32) */
const COMBO_CAP = 6;
/** Üst üste bu kadar el satır silinmezse kombo biter */
const COMBO_MISSES = 2;
/** Hız kademesi başına yerçekimi (ms/satır): her kademe ~%8 hızlanır, en sonda 10 kat hızlı */
/** Kaç parçada bir hız kademesi artar (oyun level'sız, sadece zamanla hızlanır) */
const PIECES_PER_SPEED_STEP = 25;
const GRAVITY_MS = [1000, 920, 846, 779, 716, 659, 606, 558, 513, 472, 434, 400, 368, 338, 311, 286, 263, 242, 223, 205, 189, 174, 160, 147, 135, 124, 114, 105, 100];
const LOCK_DELAY_MS = 500;
const MAX_LOCK_RESETS = 15;

export type Mode = 'versus' | 'coop';
export type Player = 0 | 1;
export type Action = 'L' | 'R' | 'CW' | 'CCW' | 'SD' | 'HD';

export interface QueuedPiece {
  type: PieceType;
  diamond: boolean;
  /** Elmaslı karenin rot 0 tablosundaki sırası (0-3); diamond=false ise 0 */
  gemCell: number;
}

export interface ActivePiece extends QueuedPiece {
  x: number;
  y: number;
  rot: number;
  owner: Player;
}

export interface LockEvent {
  owner: Player;
  cleared: number;
  points: number;
  /** Kilitlenen parça elmaslıydı (elmas tahtaya yerleşti) */
  diamondPlaced: boolean;
  /** Bu kilitlenmede silinen satırlardaki elmas sayısı (owner'a yazıldı) */
  gems: number;
  /** Oyuncunun bu kilitlenmeden sonraki kombo serisi */
  combo: number;
  /** Silinen satırların, silinmeden önceki tahtadaki indeksleri (patlama animasyonu için) */
  rows: number[];
  /** Satır silindiyse: parça yerleşmiş ama satırlar henüz silinmemiş tahta ve elmaslar */
  preBoard?: string;
  preGems?: string;
  gameOver: boolean;
}

export interface GameOptions {
  mode: Mode;
  /** Bin parçada kaç tanesi elmaslı gelir. */
  diamondPermille?: number;
  /** Bin parçada kaç tanesi tek kare delici (X) olur. */
  drillPermille?: number;
}

/** Sütundaki en alt boş karenin satırı; sütun tamamen doluysa -1. Delici (X) buraya iner. */
export function drillTargetY(board: string[][], x: number): number {
  for (let y = HEIGHT - 1; y >= 0; y--) if (board[y][x] === '') return y;
  return -1;
}

/**
 * Ortak tahtada sırayla oynanan Tetris. Parça i'yi oyuncu (i % 2) kontrol eder.
 * Tamamen deterministik: aynı seed + aynı girdi dizisi = aynı sonuç.
 * Dart istemcisindeki motor bunun birebir karşılığıdır (shared/fixtures ile test edilir).
 */
export class Game {
  readonly mode: Mode;
  readonly seed: number;
  /** board[y][x]: '' boş; büyük harf = oyuncu 0, küçük harf = oyuncu 1 */
  readonly board: string[][];
  /** gems[y][x]: 1 = bu karede elmas var */
  readonly gems: number[][];
  piece!: ActivePiece;
  pieceIndex = -1;
  readonly queue: QueuedPiece[] = [];
  readonly scores: [number, number] = [0, 0];
  readonly diamonds: [number, number] = [0, 0];
  /** Her oyuncunun kendi parçalarıyla üst üste satır silme serisi */
  readonly combos: [number, number] = [0, 0];
  /** Seri sürerken oyuncunun art arda satır silemediği el sayısı */
  readonly comboMisses: [number, number] = [0, 0];
  lines = 0;
  over = false;

  private readonly bagRng: Rng;
  private readonly diamondRng: Rng;
  private readonly drillRng: Rng;
  private readonly diamondPermille: number;
  private readonly drillPermille: number;
  private gravityAcc = 0;
  private lockAcc = 0;
  private lockResets = 0;

  constructor(seed: number, opts: GameOptions) {
    this.seed = seed >>> 0;
    this.mode = opts.mode;
    this.diamondPermille = opts.diamondPermille ?? 30;
    this.drillPermille = opts.drillPermille ?? 15;
    this.bagRng = new Rng(this.seed);
    this.diamondRng = new Rng((this.seed ^ 0x9e3779b9) >>> 0);
    this.drillRng = new Rng((this.seed ^ 0x85ebca6b) >>> 0);
    this.board = Array.from({ length: HEIGHT }, () => Array<string>(WIDTH).fill(''));
    this.gems = Array.from({ length: HEIGHT }, () => Array<number>(WIDTH).fill(0));
    this.fillQueue();
    this.spawn();
  }

  get activePlayer(): Player {
    return (this.pieceIndex % 2) as Player;
  }

  get gravityMs(): number {
    return GRAVITY_MS[Math.min(Math.floor(this.pieceIndex / PIECES_PER_SPEED_STEP), GRAVITY_MS.length - 1)];
  }

  /** Aktif oyuncunun girdisi. Geçersizse (sıra değil / hareket imkânsız) false. */
  input(player: Player, action: Action): { ok: boolean; lock?: LockEvent } {
    if (this.over || player !== this.activePlayer) return { ok: false };
    switch (action) {
      case 'L':
        return { ok: this.shift(-1) };
      case 'R':
        return { ok: this.shift(1) };
      case 'CW':
        return { ok: this.rotate(1) };
      case 'CCW':
        return { ok: this.rotate(-1) };
      case 'SD': {
        if (!this.fits(this.piece.x, this.piece.y + 1, this.piece.rot)) return { ok: false };
        this.piece.y++;
        this.gravityAcc = 0;
        return { ok: true };
      }
      case 'HD': {
        while (this.fits(this.piece.x, this.piece.y + 1, this.piece.rot)) this.piece.y++;
        return { ok: true, lock: this.lock() };
      }
    }
  }

  /** Zamanı ilerletir (yerçekimi + kilit gecikmesi). Kilitlenme olursa olayı döner. */
  advance(ms: number): LockEvent | undefined {
    if (this.over) return;
    if (this.grounded()) {
      this.lockAcc += ms;
      if (this.lockAcc >= LOCK_DELAY_MS) return this.lock();
      return;
    }
    this.gravityAcc += ms;
    while (this.gravityAcc >= this.gravityMs) {
      this.gravityAcc -= this.gravityMs;
      if (!this.fits(this.piece.x, this.piece.y + 1, this.piece.rot)) break;
      this.piece.y++;
    }
  }

  ghostY(): number {
    let y = this.piece.y;
    while (this.fits(this.piece.x, y + 1, this.piece.rot)) y++;
    return y;
  }

  /** Tahtanın kompakt gösterimi: HEIGHT*WIDTH karakter, boş hücre '.' */
  boardString(): string {
    return this.board.map((row) => row.map((c) => c || '.').join('')).join('');
  }

  /** Elmaslı hücreler: HEIGHT*WIDTH karakter, '*' elmas, '.' yok */
  gemString(): string {
    return this.gems.map((row) => row.map((g) => (g ? '*' : '.')).join('')).join('');
  }

  private grounded(): boolean {
    return !this.fits(this.piece.x, this.piece.y + 1, this.piece.rot);
  }

  private shift(dx: number): boolean {
    if (!this.fits(this.piece.x + dx, this.piece.y, this.piece.rot)) return false;
    this.piece.x += dx;
    this.onMoved();
    return true;
  }

  private rotate(dir: 1 | -1): boolean {
    const from = this.piece.rot;
    const to = (from + dir + 4) % 4;
    for (const [dx, dy] of kicksFor(this.piece.type, from, to)) {
      if (this.fits(this.piece.x + dx, this.piece.y + dy, to)) {
        this.piece.x += dx;
        this.piece.y += dy;
        this.piece.rot = to;
        this.onMoved();
        return true;
      }
    }
    return false;
  }

  private onMoved() {
    if (this.lockResets < MAX_LOCK_RESETS) {
      this.lockAcc = 0;
      this.lockResets++;
    }
  }

  private fits(x: number, y: number, rot: number): boolean {
    if (this.piece.type === 'X') {
      // Delici: dolu kareleri yok sayar, sütundaki en alt boşluğun altına inemez
      const bx = x + 1;
      return bx >= 0 && bx < WIDTH && y <= drillTargetY(this.board, bx);
    }
    for (const [cx, cy] of cellsOf(this.piece.type, rot)) {
      const bx = x + cx;
      const by = y + cy;
      if (bx < 0 || bx >= WIDTH || by >= HEIGHT) return false;
      if (by >= 0 && this.board[by][bx] !== '') return false;
    }
    return true;
  }

  private lock(): LockEvent {
    const p = this.piece;
    const mark = p.owner === 0 ? p.type : p.type.toLowerCase();
    for (const [cx, cy] of cellsOf(p.type, p.rot)) {
      const by = p.y + cy;
      if (by >= 0) this.board[by][p.x + cx] = mark;
    }
    if (p.diamond) {
      const [gx, gy] = gemCellOf(p.type, p.rot, p.gemCell);
      if (p.y + gy >= 0) this.gems[p.y + gy][p.x + gx] = 1;
    }

    // Animasyon için silinmeden önceki hâl
    const rows: number[] = [];
    for (let y = 0; y < HEIGHT; y++) if (this.board[y].every((c) => c !== '')) rows.push(y);
    const preBoard = rows.length ? this.boardString() : undefined;
    const preGems = rows.length ? this.gemString() : undefined;

    // Silinen satırlardaki elmaslar satırı silen oyuncuya gider
    let cleared = 0;
    let gems = 0;
    for (let y = HEIGHT - 1; y >= 0; ) {
      if (this.board[y].every((c) => c !== '')) {
        gems += this.gems[y].reduce((a, b) => a + b, 0);
        this.board.splice(y, 1);
        this.board.unshift(Array<string>(WIDTH).fill(''));
        this.gems.splice(y, 1);
        this.gems.unshift(Array<number>(WIDTH).fill(0));
        cleared++;
      } else {
        y--;
      }
    }

    // Kombo: oyuncunun kendi parçası satır sildikçe artar; üst üste 2 elinde silmezse biter
    if (cleared > 0) {
      this.combos[p.owner]++;
      this.comboMisses[p.owner] = 0;
    } else if (++this.comboMisses[p.owner] >= COMBO_MISSES) {
      this.combos[p.owner] = 0;
      this.comboMisses[p.owner] = 0;
    }
    const combo = this.combos[p.owner];
    // Puan = satır puanı × 2^(kombo-1). Level puanı etkilemez, sadece hızı artırır.
    const points = cleared > 0 ? LINE_POINTS[cleared] * (1 << (Math.min(combo, COMBO_CAP) - 1)) : 0;
    this.scores[p.owner] += points;
    this.diamonds[p.owner] += gems;
    this.lines += cleared;

    this.spawn();
    return { owner: p.owner, cleared, points, diamondPlaced: p.diamond, gems, combo, rows, preBoard, preGems, gameOver: this.over };
  }

  private spawn() {
    const next = this.queue.shift()!;
    this.fillQueue();
    this.pieceIndex++;
    // Parça doğduğu anda tamamı görünsün: en üst karesi görünür alanın ilk satırında
    const topY = Math.min(...cellsOf(next.type, 0).map(([, cy]) => cy));
    this.piece = { ...next, x: SPAWN_X, y: HIDDEN_ROWS - topY, rot: 0, owner: this.activePlayer };
    this.gravityAcc = 0;
    this.lockAcc = 0;
    this.lockResets = 0;
    if (!this.fits(this.piece.x, this.piece.y, 0)) this.over = true;
  }

  private fillQueue() {
    while (this.queue.length < 6) {
      const bag = [...PIECE_TYPES];
      for (let i = bag.length - 1; i > 0; i--) {
        const j = this.bagRng.nextInt(i + 1);
        [bag[i], bag[j]] = [bag[j], bag[i]];
      }
      for (const bagType of bag) {
        const drill = this.drillRng.nextInt(1000) < this.drillPermille;
        const diamond = this.diamondRng.nextInt(1000) < this.diamondPermille;
        const gemCell = diamond ? this.diamondRng.nextInt(4) : 0;
        // Delici tek kare her zaman elmas: joker gibi araya girer, ödül getirir
        this.queue.push({ type: drill ? 'X' : bagType, diamond: diamond || drill, gemCell: drill ? 0 : gemCell });
      }
    }
  }

  /** Maç sonu ödülleri: rekabette herkes kendi kazancını, işbirliğinde toplamı alır. */
  finalRewards(): { score: number; diamonds: number }[] {
    if (this.mode === 'coop') {
      const score = this.scores[0] + this.scores[1];
      const diamonds = this.diamonds[0] + this.diamonds[1];
      return [{ score, diamonds }, { score, diamonds }];
    }
    return [0, 1].map((i) => ({ score: this.scores[i], diamonds: this.diamonds[i] }));
  }
}
