// mulberry32: küçük, deterministik, Dart'ta birebir aynı şekilde yazılabilir.
export class Rng {
  private s: number;
  constructor(seed: number) {
    this.s = seed >>> 0;
  }
  /** [0, 2^32) tamsayı */
  nextU32(): number {
    this.s = (this.s + 0x6d2b79f5) >>> 0;
    let t = this.s;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return (t ^ (t >>> 14)) >>> 0;
  }
  /** [0, n) tamsayı */
  nextInt(n: number): number {
    return this.nextU32() % n;
  }
}
