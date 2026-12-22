/** Jeton kovası: saniyede `perSec` jeton dolar, en fazla `burst` birikir. Her istek bir jeton harcar. */
export class TokenBucket {
  private tokens: number;
  private last: number;

  constructor(
    private readonly perSec: number,
    private readonly burst: number,
    private readonly now: () => number = Date.now,
  ) {
    this.tokens = burst;
    this.last = now();
  }

  /** Jeton varsa harcar ve true döner; yoksa istek reddedilmeli */
  take(): boolean {
    this.refill();
    if (this.tokens < 1) return false;
    this.tokens--;
    return true;
  }

  /** Kova tamamen dolmuşsa (uzun süre kullanılmamış) true: eski kayıtları temizlemek için */
  get idle(): boolean {
    this.refill();
    return this.tokens >= this.burst;
  }

  private refill() {
    const t = this.now();
    this.tokens = Math.min(this.burst, this.tokens + ((t - this.last) / 1000) * this.perSec);
    this.last = t;
  }
}

/** Anahtar başına (IP, kullanıcı) ayrı kova tutar; dolu kovaları ara ara siler */
export class KeyedLimiter {
  private buckets = new Map<string, TokenBucket>();

  constructor(
    private readonly perSec: number,
    private readonly burst: number,
    private readonly now: () => number = Date.now,
  ) {}

  take(key: string): boolean {
    if (this.buckets.size > 10_000) {
      for (const [k, b] of this.buckets) if (b.idle) this.buckets.delete(k);
    }
    let b = this.buckets.get(key);
    if (!b) this.buckets.set(key, (b = new TokenBucket(this.perSec, this.burst, this.now)));
    return b.take();
  }
}
