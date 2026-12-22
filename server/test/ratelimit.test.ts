import { describe, expect, it } from 'vitest';
import { KeyedLimiter, TokenBucket } from '../src/net/ratelimit.js';

describe('hız sınırı', () => {
  it('kova boşalınca reddeder, zamanla dolar', () => {
    let t = 0;
    const b = new TokenBucket(2, 3, () => t);
    expect([b.take(), b.take(), b.take(), b.take()]).toEqual([true, true, true, false]);
    t = 500; // 0.5 sn → 1 jeton
    expect(b.take()).toBe(true);
    expect(b.take()).toBe(false);
    t = 10_000; // en fazla burst kadar birikir
    expect([b.take(), b.take(), b.take(), b.take()]).toEqual([true, true, true, false]);
  });

  it('her anahtarın kendi kovası var', () => {
    const l = new KeyedLimiter(0, 1, () => 0);
    expect(l.take('a')).toBe(true);
    expect(l.take('a')).toBe(false);
    expect(l.take('b')).toBe(true);
  });
});
