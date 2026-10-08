import { describe, expect, it } from 'vitest';
import { Match, MatchResult, RECONNECT_GRACE_MS } from '../src/match/match.js';
import type { User } from '../src/auth/users.js';

const u = (id: string): User => ({ id, provider: 'dev', providerSub: id, displayName: id, friendCode: 'DD-TEST00', level: 1, xp: 0, xpNext: 100, diamonds: 0, games: 0, wins: 0, bestScore: 0 });

function setup(mode: 'versus' | 'coop' = 'versus') {
  let t = 0;
  const inbox: Record<string, any[]> = { a: [], b: [] };
  let result: MatchResult | undefined;
  const m = new Match(
    mode,
    { user: u('a'), send: (x) => inbox.a.push(x) },
    { user: u('b'), send: (x) => inbox.b.push(x) },
    (r) => (result = r),
    { seed: 1, now: () => t },
  );
  // start() zamanlayıcı kurar; testte tick'i elle çağırıyoruz
  (m as any).slots.forEach((_: unknown, i: number) => (m as any).sendStart(i));
  const startA = inbox.a.find((x) => x.t === 'matchStart');
  const first = startA.you === 0 ? 'a' : 'b';
  const second = first === 'a' ? 'b' : 'a';
  return { m, inbox, first, second, result: () => result, setTime: (v: number) => (t = v) };
}

describe('Match', () => {
  it('iki oyuncuya da matchStart gider, sıralar farklı', () => {
    const { inbox } = setup();
    const sa = inbox.a.find((x) => x.t === 'matchStart');
    const sb = inbox.b.find((x) => x.t === 'matchStart');
    expect(sa.you + sb.you).toBe(1);
    expect(sa.state.board).toHaveLength(242);
  });

  it('sadece aktif oyuncunun girdisi kabul edilir ve hareket iki tarafa yayınlanır', () => {
    const { m, inbox, first, second } = setup();
    m.input(second, 1, 'L');
    expect(inbox[second].at(-1)).toMatchObject({ t: 'ack', seq: 1, ok: false });

    m.input(first, 1, 'L');
    expect(inbox[first].find((x) => x.t === 'ack')).toMatchObject({ seq: 1, ok: true });
    expect(inbox[second].at(-1)).toMatchObject({ t: 'piece', idx: 0 });

    m.input(first, 2, 'HD');
    const locked = inbox[second].find((x) => x.t === 'locked');
    expect(locked.state.active).toBe(1);
    // artık ikinci oyuncunun sırası
    m.input(second, 2, 'R');
    expect(inbox[second].at(-1).t).toBe('piece');
  });

  it('bağlantısı kopan oyuncu süre içinde dönmezse maç terk ile biter', () => {
    const { m, inbox, first, second, result, setTime } = setup();
    m.disconnect(first);
    expect(inbox[second].at(-1)).toEqual({ t: 'opponent', connected: false });
    setTime(RECONNECT_GRACE_MS + 1);
    m.tick(50);
    expect(result()?.reason).toBe('abandon');
    const over = inbox[second].find((x) => x.t === 'gameOver');
    expect(over.reason).toBe('abandon');
  });

  it('süre içinde dönen oyuncu durumu yeniden alır', () => {
    const { m, inbox, first, second, result, setTime } = setup();
    m.disconnect(first);
    setTime(5_000);
    const fresh: any[] = [];
    m.reconnect(first, (x) => fresh.push(x));
    expect(fresh[0].t).toBe('matchStart');
    expect(inbox[second].at(-1)).toEqual({ t: 'opponent', connected: true });
    setTime(RECONNECT_GRACE_MS + 1);
    m.tick(50);
    expect(result()).toBeUndefined();
  });

  it('rekabette maçı terk eden ödül alamaz, işbirliğinde toplam paylaşılır', () => {
    const v = setup('versus');
    v.m.game.scores[0] = 100;
    v.m.game.scores[1] = 100;
    v.m.leave('a');
    const ra = v.result()!.players.find((p) => p.userId === 'a')!;
    const rb = v.result()!.players.find((p) => p.userId === 'b')!;
    expect(ra.score).toBe(0);
    expect(rb.score).toBe(100);

    const c = setup('coop');
    c.m.game.scores[0] = 100;
    c.m.game.scores[1] = 50;
    c.m.game.diamonds[1] = 2;
    for (let i = 0; i < 200 && c.result() === undefined; i++) {
      c.m.input(c.m.game.activePlayer === 0 ? c.first : c.second, i, 'HD');
    }
    expect(c.result()!.reason).toBe('topout');
    const [p1, p2] = c.result()!.players;
    expect(p1.score).toBe(p2.score);
    expect(p1.diamonds).toBe(p2.diamonds);
    expect(p1.diamonds).toBeGreaterThanOrEqual(2);
  });
});
