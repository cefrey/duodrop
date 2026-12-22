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

  it('arkadaş kodu ile eklenir, davetle maç başlar', async () => {
    const e = client(await login('Ece'));
    const f = client(await login('Fatih'));
    const fh = await f.wait('hello');
    await e.wait('hello');

    e.send({ t: 'friendAdd', code: fh.user.friendCode });
    expect((await e.wait('friendResult')).result).toBe('sent');
    const req = await f.wait('friendRequest');
    expect(req.from.name).toBe('Ece');
    f.send({ t: 'friendRespond', userId: req.from.id, accept: true });
    const list = await e.wait('friends', (m) => m.friends.length === 1);
    expect(list.friends[0]).toMatchObject({ name: 'Fatih', status: 'online' });

    // davet reddi
    e.send({ t: 'invite', userId: fh.user.id, mode: 'versus' });
    const inv = await f.wait('invite');
    expect(inv.from.name).toBe('Ece');
    f.send({ t: 'inviteRespond', id: inv.id, accept: false });
    expect((await e.wait('inviteEnded', (m) => m.id === inv.id)).reason).toBe('declined');

    // davet kabulü → maç
    e.send({ t: 'invite', userId: fh.user.id, mode: 'coop' });
    const inv2 = await f.wait('invite', (m) => m.id !== inv.id);
    f.send({ t: 'inviteRespond', id: inv2.id, accept: true });
    const start = await e.wait('matchStart');
    expect(start.mode).toBe('coop');
    expect(await f.wait('matchStart')).toBeTruthy();
    expect((await e.wait('presence', (m) => m.status === 'playing')).userId).toBe(fh.user.id);
    e.ws.close();
    f.ws.close();
  }, 5000);

  it('arkadaş olmayan davet edilemez', async () => {
    const g = client(await login('Gül'));
    const h = client(await login('Hakan'));
    await g.wait('hello');
    const hh = await h.wait('hello');
    g.send({ t: 'invite', userId: hh.user.id, mode: 'versus' });
    expect((await g.wait('error')).code).toBe('invite_failed');
    g.ws.close();
    h.ws.close();
  });

  it('aynı hesap ikinci cihazdan bağlanınca eski bağlantı kapanır', async () => {
    const token = await login('İpek');
    const old = client(token);
    await old.wait('hello');
    const closed = new Promise<number>((r) => old.ws.on('close', (code) => r(code)));
    const cur = client(token);
    await cur.wait('hello');
    expect((await old.wait('error')).code).toBe('replaced');
    expect(await closed).toBe(4001);
    // yeni bağlantı çalışmaya devam eder
    cur.send({ t: 'ping' });
    expect(await cur.wait('pong')).toBeTruthy();
    cur.ws.close();
  });

  it('çok hızlı mesaj gönderen bağlantı sınırlanır', async () => {
    const c = client(await login('Jale'));
    await c.wait('hello');
    for (let i = 0; i < 200; i++) c.send({ t: 'ping' });
    expect((await c.wait('error')).code).toBe('rate_limited');
    expect(c.msgs.filter((m) => m.t === 'pong').length).toBeLessThan(200);
    c.ws.close();
  });

  it('WebSocket yerine HTTP yoklama ile bağlanılır', async () => {
    const token = await login('Kaan');
    const open = await fetch(`http://${base}/rt/open`, { method: 'POST', headers: { authorization: `Bearer ${token}` } });
    const { sid } = await open.json();
    const poll = async () => (await fetch(`http://${base}/rt/poll`, { method: 'POST', headers: { 'x-sid': sid } })).json();
    const first = await poll();
    expect(first.msgs.map((m: any) => m.t)).toContain('hello');
    const send = await fetch(`http://${base}/rt/send`, {
      method: 'POST',
      headers: { 'x-sid': sid, 'content-type': 'application/json' },
      body: JSON.stringify({ msgs: [{ t: 'ping' }] }),
    });
    expect(send.status).toBe(204);
    expect((await poll()).msgs).toEqual([{ t: 'pong' }]);
    // aynı hesap WebSocket ile bağlanınca yoklama bağlantısı kapanır
    const ws = client(token);
    await ws.wait('hello');
    expect((await poll()).msgs[0].code).toBe('replaced');
    expect((await fetch(`http://${base}/rt/poll`, { method: 'POST', headers: { 'x-sid': sid } })).status).toBe(410);
    ws.ws.close();
  });

  it('geçersiz token ile yoklama açılamaz', async () => {
    const res = await fetch(`http://${base}/rt/open`, { method: 'POST', headers: { authorization: 'Bearer bad' } });
    expect(res.status).toBe(401);
  });
});
