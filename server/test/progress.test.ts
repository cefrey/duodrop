import { describe, expect, it } from 'vitest';
import { addXp, matchXp, outcomes, xpToNext } from '../src/progress/xp.js';
import { SqliteUserStore } from '../src/auth/users.js';

describe('XP ve level', () => {
  it('level eğrisi', () => {
    expect(xpToNext(1)).toBe(100);
    expect(xpToNext(2)).toBe(283);
    expect(xpToNext(10)).toBe(3162);
  });

  it('XP devreder, birden çok level atlanabilir', () => {
    expect(addXp(1, 90, 20)).toEqual({ level: 2, xp: 10 });
    expect(addXp(1, 0, 100 + 283 + 5)).toEqual({ level: 3, xp: 5 });
  });

  it('maç sonuçları', () => {
    expect(outcomes('versus', [100, 50])).toEqual(['win', 'loss']);
    expect(outcomes('versus', [50, 50])).toEqual(['draw', 'draw']);
    expect(outcomes('versus', [500, 0], 0)).toEqual(['quit', 'win']);
    expect(outcomes('coop', [300, 300])).toEqual(['coop', 'coop']);
    expect(matchXp(1000, 'win')).toBe(20 + 50 + 30);
    expect(matchXp(1000, 'quit')).toBe(0);
  });
});

describe('SqliteUserStore', () => {
  it('kullanıcı oluşturur ve aynı sağlayıcı kimliğinde günceller', async () => {
    const s = new SqliteUserStore();
    const a = await s.upsertByProvider({ provider: 'dev', providerSub: 'ali', displayName: 'Ali' });
    const b = await s.upsertByProvider({ provider: 'dev', providerSub: 'ali', displayName: 'Ali2' });
    expect(b.id).toBe(a.id);
    expect(b.displayName).toBe('Ali2');
    expect(a).toMatchObject({ level: 1, xp: 0, xpNext: 100, diamonds: 0, games: 0 });
  });

  it('maç sonucunu yazar, elması ekler, aynı maçı iki kez yazmaz', async () => {
    const s = new SqliteUserStore();
    const a = await s.upsertByProvider({ provider: 'dev', providerSub: 'a', displayName: 'A' });
    const b = await s.upsertByProvider({ provider: 'dev', providerSub: 'b', displayName: 'B' });
    const rec = {
      matchId: 'm1',
      mode: 'versus' as const,
      players: [
        { userId: a.id, score: 1700, diamonds: 2 },
        { userId: b.id, score: 300, diamonds: 0 },
      ],
    };
    const p = await s.recordMatch(rec);
    expect(p[0]).toMatchObject({ outcome: 'win', xpGained: 20 + 85 + 30, diamondsGained: 2, levelBefore: 1 });
    expect(p[0].user).toMatchObject({ level: 2, xp: 35, diamonds: 2, games: 1, wins: 1, bestScore: 1700 });
    expect(p[1].user).toMatchObject({ level: 1, xp: 35, games: 1, wins: 0 });
    expect(await s.recordMatch(rec)).toEqual([]);
    expect((await s.get(a.id))!.diamonds).toBe(2);
  });
});
