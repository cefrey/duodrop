import { describe, expect, it } from 'vitest';
import { Matchmaker, levelWindow } from '../src/match/matchmaker.js';
import type { User } from '../src/auth/users.js';

const u = (id: string, level: number): User => ({ id, provider: 'dev', providerSub: id, displayName: id, friendCode: 'DD-TEST00', level, xp: 0, xpNext: 100, diamonds: 0, games: 0, wins: 0, bestScore: 0 });

describe('Matchmaker', () => {
  it('level penceresi zamanla genişler', () => {
    expect(levelWindow(0)).toBe(2);
    expect(levelWindow(5_000)).toBe(4);
    expect(levelWindow(29_999)).toBe(12);
    expect(levelWindow(30_000)).toBe(Infinity);
  });

  it('yakın level olanı tercih eder', () => {
    let t = 0;
    const mm = new Matchmaker(() => t);
    mm.enqueue(u('a', 10), 'versus');
    mm.enqueue(u('far', 1), 'versus');
    mm.enqueue(u('near', 11), 'versus');
    const pairs = mm.pair();
    expect(pairs).toHaveLength(1);
    expect(pairs[0].map((e) => e.user.id).sort()).toEqual(['a', 'near']);
    expect(mm.isQueued('far')).toBe(true);
  });

  it('uzak level beklemeyle sonunda eşleşir', () => {
    let t = 0;
    const mm = new Matchmaker(() => t);
    mm.enqueue(u('a', 1), 'versus');
    mm.enqueue(u('b', 40), 'versus');
    expect(mm.pair()).toHaveLength(0);
    t = 30_000;
    expect(mm.pair()).toHaveLength(1);
  });

  it('farklı modlar eşleşmez', () => {
    const mm = new Matchmaker(() => 0);
    mm.enqueue(u('a', 1), 'versus');
    mm.enqueue(u('b', 1), 'coop');
    expect(mm.pair()).toHaveLength(0);
  });

  it('oda kodu ile katılma, kendi odasına katılamama, süre dolması', () => {
    let t = 0;
    const mm = new Matchmaker(() => t);
    const room = mm.createRoom(u('host', 1), 'coop');
    expect(room.code).toMatch(/^[A-Z2-9]{6}$/);
    expect(mm.takeRoom(room.code, 'host')).toBeUndefined();
    expect(mm.takeRoom(room.code.toLowerCase(), 'guest')?.host.id).toBe('host');
    expect(mm.takeRoom(room.code, 'guest2')).toBeUndefined(); // tek kullanımlık

    const r2 = mm.createRoom(u('host', 1), 'coop');
    t = 11 * 60_000;
    expect(mm.takeRoom(r2.code, 'guest')).toBeUndefined();
  });
});
