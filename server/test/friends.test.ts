import { describe, expect, it } from 'vitest';
import { normalizeFriendCode, SqliteUserStore } from '../src/auth/users.js';
import { FriendStore } from '../src/social/friends.js';

async function setup() {
  const users = new SqliteUserStore();
  const friends = new FriendStore(users.db);
  const mk = (n: string) => users.upsertByProvider({ provider: 'dev', providerSub: n, displayName: n });
  return { users, friends, a: await mk('Ali'), b: await mk('Banu'), c: await mk('Cem') };
}

describe('arkadaş kodu', () => {
  it('her kullanıcıya benzersiz kod verilir ve kodla bulunur', async () => {
    const { users, a, b } = await setup();
    expect(a.friendCode).toMatch(/^DD-[2-9A-HJ-NP-Z]{6}$/);
    expect(a.friendCode).not.toBe(b.friendCode);
    expect((await users.findByFriendCode(a.friendCode.toLowerCase()))?.id).toBe(a.id);
    expect((await users.findByFriendCode(a.friendCode.slice(3)))?.id).toBe(a.id);
    expect(await users.findByFriendCode('DD-XXXXXX')).toBeUndefined();
  });

  it('kod sadeleştirme', () => {
    expect(normalizeFriendCode(' dd-7k3p9q ')).toBe('7K3P9Q');
    expect(normalizeFriendCode('7K3P9Q')).toBe('7K3P9Q');
  });
});

describe('FriendStore', () => {
  it('istek → kabul → arkadaş', async () => {
    const { friends: f, a, b } = await setup();
    expect(f.request(a.id, b.id)).toBe('sent');
    expect(f.relation(a.id, b.id)).toBe('outgoing');
    expect(f.relation(b.id, a.id)).toBe('incoming');
    expect(f.request(a.id, b.id)).toBe('already');
    expect(f.list(b.id).incoming.map((u) => u.name)).toEqual(['Ali']);
    expect(f.respond(b.id, a.id, true)).toBe(true);
    expect(f.relation(a.id, b.id)).toBe('friends');
    expect(f.list(a.id).friends.map((u) => u.name)).toEqual(['Banu']);
    expect(f.friendIds(b.id)).toEqual([a.id]);
  });

  it('karşılıklı istek doğrudan arkadaş yapar; ret isteği siler', async () => {
    const { friends: f, a, b, c } = await setup();
    f.request(a.id, b.id);
    expect(f.request(b.id, a.id)).toBe('accepted');
    expect(f.relation(a.id, b.id)).toBe('friends');
    f.request(c.id, a.id);
    expect(f.respond(a.id, c.id, false)).toBe(true);
    expect(f.relation(a.id, c.id)).toBe('none');
    expect(f.request(a.id, a.id)).toBe('self');
  });

  it('engelleme arkadaşlığı siler ve yeni isteği önler', async () => {
    const { friends: f, a, b } = await setup();
    f.request(a.id, b.id);
    f.respond(b.id, a.id, true);
    f.block(b.id, a.id);
    expect(f.relation(a.id, b.id)).toBe('blocked');
    expect(f.request(a.id, b.id)).toBe('blocked');
    f.unblock(b.id, a.id);
    expect(f.request(a.id, b.id)).toBe('sent');
  });

  it('son oynadıklar listesi', async () => {
    const { users, friends: f, a, b, c } = await setup();
    await users.recordMatch({
      matchId: 'm1',
      mode: 'versus',
      players: [
        { userId: a.id, score: 10, diamonds: 0 },
        { userId: b.id, score: 5, diamonds: 0 },
      ],
    });
    await users.recordMatch({
      matchId: 'm2',
      mode: 'coop',
      players: [
        { userId: c.id, score: 10, diamonds: 0 },
        { userId: a.id, score: 10, diamonds: 0 },
      ],
    });
    const r = f.recent(a.id);
    expect(r.map((u) => u.name).sort()).toEqual(['Banu', 'Cem']);
    expect(r.every((u) => u.relation === 'none')).toBe(true);
    f.block(a.id, b.id);
    expect(f.recent(a.id).map((u) => u.name)).toEqual(['Cem']);
  });
});
