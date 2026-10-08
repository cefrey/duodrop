import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import WebSocket from 'ws';
import type { FastifyInstance } from 'fastify';

let app: FastifyInstance;
let base: string;

beforeAll(async () => {
  process.env.DEV_AUTH = '1';
  const { buildServer } = await import('../src/index.js');
  app = buildServer({ dbPath: ':memory:' });
  app.log.level = 'warn';
  await app.listen({ port: 0, host: '127.0.0.1' });
  const addr = app.server.address() as { port: number };
  base = `127.0.0.1:${addr.port}`;
});

afterAll(() => app.close());

async function login(name: string) {
  const res = await fetch(`http://${base}/auth/dev`, {
    method: 'POST',
    headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ name }),
  });
  return (await res.json()).token as string;
}

function client(token: string) {
  const ws = new WebSocket(`ws://${base}/ws?token=${token}`);
  const msgs: any[] = [];
  const waiters: { pred: (m: any) => boolean; resolve: (m: any) => void }[] = [];
  ws.on('message', (d) => {
    const m = JSON.parse(d.toString());
    msgs.push(m);
    for (const w of [...waiters]) if (w.pred(m)) { waiters.splice(waiters.indexOf(w), 1); w.resolve(m); }
  });
  return {
    ws,
    msgs,
    send: (m: object) => ws.send(JSON.stringify(m)),
    wait: (t: string, pred: (m: any) => boolean = () => true): Promise<any> => {
      const found = msgs.find((m) => m.t === t && pred(m));
      if (found) return Promise.resolve(found);
      return new Promise((resolve) => waiters.push({ pred: (m) => m.t === t && pred(m), resolve }));
    },
  };
}

describe('uçtan uca', () => {
  it('geçersiz token reddedilir', async () => {
    const ws = new WebSocket(`ws://${base}/ws?token=bad`);
    await new Promise<void>((r) => ws.on('error', () => r()));
  });

  it('oda koduyla eşleşip sırayla oynarlar', async () => {
    const a = client(await login('Ayşe'));
    const b = client(await login('Bora'));
    await a.wait('hello');
    await b.wait('hello');

    a.send({ t: 'createRoom', mode: 'versus' });
    const { code } = await a.wait('roomCreated');
    b.send({ t: 'joinRoom', code });

    const sa = await a.wait('matchStart');
    const sb = await b.wait('matchStart');
    expect(sa.matchId).toBe(sb.matchId);
    const [first, second] = sa.you === 0 ? [a, b] : [b, a];

    first.send({ t: 'input', seq: 1, a: 'HD' });
    const l1 = await second.wait('locked', (m) => m.state.idx === 1);
    expect(l1.lock.owner).toBe(0);

    second.send({ t: 'input', seq: 1, a: 'HD' });
    const l2 = await first.wait('locked', (m) => m.state.idx === 2);
    expect(l2.lock.owner).toBe(1);

    // terk: rekabette terk eden kaybeder
    first.send({ t: 'leave' });
    const over = await second.wait('gameOver');
    expect(over.reason).toBe('leave');
    // sonuç kalıcı kaydedilir: kalan oyuncu galip sayılır, terk eden XP alamaz
    const pw = await second.wait('progress');
    expect(pw.outcome).toBe('win');
    expect(pw.user.games).toBe(1);
    const pq = await first.wait('progress');
    expect(pq).toMatchObject({ outcome: 'quit', xpGained: 0 });
    a.ws.close();
    b.ws.close();
  });

  it('rastgele kuyrukta eşleşirler', async () => {
    const a = client(await login('Cem'));
    const b = client(await login('Deniz'));
    await a.wait('hello');
    await b.wait('hello');
    a.send({ t: 'queue', mode: 'coop' });
    b.send({ t: 'queue', mode: 'coop' });
    const s = await a.wait('matchStart');
    expect(s.mode).toBe('coop');
    a.ws.close();
    b.ws.close();
  }, 5000);
});
