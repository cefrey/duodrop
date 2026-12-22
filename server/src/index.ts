import { randomBytes } from 'node:crypto';
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { pathToFileURL } from 'node:url';
import Fastify from 'fastify';
import { WebSocketServer } from 'ws';
import { SqliteUserStore, User } from './auth/users.js';
import { signSession, verifyGoogleIdToken, verifySession } from './auth/tokens.js';
import { Hub } from './net/hub.js';
import { PollTransport } from './net/poll.js';
import { KeyedLimiter, TokenBucket } from './net/ratelimit.js';
import type { Send } from './match/match.js';
import { FriendStore } from './social/friends.js';

const PORT = Number(process.env.PORT ?? 8080);
const GOOGLE_CLIENT_IDS = (process.env.GOOGLE_CLIENT_IDS ?? '').split(',').filter(Boolean);
const DEV_AUTH = process.env.DEV_AUTH === '1';
const DIAMOND_PERMILLE = Number(process.env.DIAMOND_PERMILLE ?? 30);
const DB_PATH = process.env.DB_PATH ?? 'data/duodrop.db';
/** Alt yolda yayınlanıyorsa (ör. karaokedi.com/duodrop → '/duodrop'): hosting istekleri bu önekle iletir */
const BASE_PATH = (process.env.BASE_PATH ?? '').replace(/\/+$/, '');

/** '/duodrop/ws?x' → '/ws?x'; önek yoksa olduğu gibi */
export function stripBase(url: string, base = BASE_PATH): string {
  if (!base || !url.startsWith(base)) return url;
  const rest = url.slice(base.length);
  if (rest === '') return '/';
  if (rest[0] === '/') return rest;
  return rest[0] === '?' ? '/' + rest : url; // '/duodropx' gibi başka bir yol
}

/** JWT anahtarı: JWT_SECRET'tan; yoksa veritabanının yanındaki dosyadan (ilk açılışta rastgele üretilir).
 *  Sabit bir varsayılan anahtar olmamalı: depo herkese açık, onu bilen herkes adına token üretebilirdi. */
function jwtSecret(dbPath: string): string {
  if (process.env.JWT_SECRET) return process.env.JWT_SECRET;
  if (dbPath === ':memory:') return randomBytes(32).toString('hex');
  const file = join(dirname(dbPath), 'jwt-secret');
  try {
    const s = readFileSync(file, 'utf8').trim();
    if (s) return s;
  } catch {
    // ilk açılış: aşağıda üretilecek
  }
  const s = randomBytes(32).toString('hex');
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, s, { mode: 0o600 });
  return s;
}

/** Cloudflare tünelinden gelen isteklerde gerçek istemci adresi bu başlıkta */
const clientIp = (req: { ip: string; headers: Record<string, string | string[] | undefined> }) =>
  String(req.headers['cf-connecting-ip'] ?? req.ip);

export function buildServer(opts: { dbPath?: string } = {}) {
  const dbPath = opts.dbPath ?? DB_PATH;
  const JWT_SECRET = jwtSecret(dbPath);
  const users = new SqliteUserStore(dbPath);
  const friends = new FriendStore(users.db);
  const hub = new Hub({
    users,
    friends,
    diamondPermille: DIAMOND_PERMILLE,
    onMatchEnd: (r) => {
      app.log.info({ match: r }, 'match ended');
      return users.recordMatch(r);
    },
  });
  const app = Fastify({ logger: true, rewriteUrl: (req) => stripBase(req.url ?? '/') });

  app.post<{ Body: { idToken?: string } }>('/auth/google', async (req, reply) => {
    if (!req.body?.idToken) return reply.code(400).send({ error: 'idToken gerekli' });
    if (GOOGLE_CLIENT_IDS.length === 0) return reply.code(500).send({ error: 'GOOGLE_CLIENT_IDS ayarlı değil' });
    try {
      const g = await verifyGoogleIdToken(req.body.idToken, GOOGLE_CLIENT_IDS);
      const user = await users.upsertByProvider({ provider: 'google', providerSub: g.sub, displayName: g.name, avatarUrl: g.picture });
      return { token: signSession(user.id, JWT_SECRET), user };
    } catch {
      return reply.code(401).send({ error: 'Google token geçersiz' });
    }
  });

  // Yalnızca geliştirme: Google olmadan isimle giriş (emülatör / test istemcileri için)
  if (DEV_AUTH) {
    // IP başına dakikada 20 giriş
    const devLogins = new KeyedLimiter(20 / 60, 20);
    app.post<{ Body: { name?: string } }>('/auth/dev', async (req, reply) => {
      if (!devLogins.take(clientIp(req))) return reply.code(429).send({ error: 'Çok fazla deneme, biraz bekle' });
      const name = req.body?.name?.trim();
      if (!name) return reply.code(400).send({ error: 'name gerekli' });
      const user = await users.upsertByProvider({ provider: 'dev', providerSub: name, displayName: name });
      return { token: signSession(user.id, JWT_SECRET), user };
    });
  }

  app.get('/me', async (req, reply) => {
    const user = await authUser(req.headers.authorization?.replace(/^Bearer /, ''));
    if (!user) return reply.code(401).send({ error: 'unauthorized' });
    return user;
  });

  // pid: hosting uygulamayı birden fazla süreçte çalıştırıyor mu (maç durumu tek süreçte tutulur)
  app.get('/health', async () => ({ ok: true, pid: process.pid }));

  /** Bağlantı başına mesaj alıcısı: hız sınırı + JSON çözme. WebSocket ve HTTP yoklama ortak kullanır. */
  function receiver(user: User, send: Send) {
    // Bağlantı başına saniyede 40 mesaj (istemci tuşa basılı tutunca 20/sn gönderir)
    const limit = new TokenBucket(40, 80);
    let warned = false;
    return (raw: unknown) => {
      if (!limit.take()) {
        if (!warned) send({ t: 'error', code: 'rate_limited', msg: 'Çok hızlı mesaj gönderiliyor' });
        warned = true;
        return;
      }
      warned = false;
      try {
        hub.handle(user, typeof raw === 'string' ? JSON.parse(raw) : raw, send);
      } catch {
        send({ t: 'error', code: 'bad_json', msg: 'Geçersiz JSON' });
      }
    };
  }

  // --- HTTP uzun yoklama: WebSocket'i geçirmeyen hosting'ler için (protocol.md, "HTTP yoklama")
  const poll = new PollTransport({
    connect: (user, send, close) => {
      hub.connect(user, send, close);
      return receiver(user, send);
    },
    disconnect: (user, send) => hub.disconnect(user, send),
  });
  const sidOf = (req: { headers: Record<string, string | string[] | undefined> }) => String(req.headers['x-sid'] ?? '');

  app.post('/rt/open', async (req, reply) => {
    const user = await authUser(req.headers.authorization?.replace(/^Bearer /, ''));
    if (!user) return reply.code(401).send({ error: 'unauthorized' });
    return { sid: poll.open(user) };
  });

  app.post('/rt/poll', async (req, reply) => {
    const msgs = await poll.poll(sidOf(req));
    if (!msgs) return reply.code(410).send({ error: 'closed' });
    return reply.header('cache-control', 'no-store').send({ msgs });
  });

  app.post<{ Body: { msgs?: unknown } }>('/rt/send', async (req, reply) => {
    const msgs = req.body?.msgs;
    if (!Array.isArray(msgs) || msgs.length > 50) return reply.code(400).send({ error: 'msgs gerekli' });
    if (!poll.send(sidOf(req), msgs)) return reply.code(410).send({ error: 'closed' });
    return reply.code(204).send();
  });

  async function authUser(token?: string | null): Promise<User | undefined> {
    if (!token) return;
    try {
      return await users.get(verifySession(token, JWT_SECRET));
    } catch {
      return;
    }
  }

  const wss = new WebSocketServer({ noServer: true, maxPayload: 4096 });
  app.server.on('upgrade', async (req, socket, head) => {
    const url = new URL(stripBase(req.url ?? ''), 'http://x');
    const user = url.pathname === '/ws' ? await authUser(url.searchParams.get('token')) : undefined;
    if (!user) {
      socket.write('HTTP/1.1 401 Unauthorized\r\n\r\n');
      return socket.destroy();
    }
    wss.handleUpgrade(req, socket, head, (ws) => {
      const send = (m: object) => ws.readyState === ws.OPEN && ws.send(JSON.stringify(m));
      // Aynı hesap başka cihazdan bağlanınca bu bağlantı kapatılır
      hub.connect(user, send, () => ws.close(4001, 'replaced'));
      const receive = receiver(user, send);
      ws.on('message', (data) => receive(data.toString()));
      ws.on('close', () => hub.disconnect(user, send));
    });
  });

  hub.startPairing();
  app.addHook('onClose', async () => {
    hub.stop();
    poll.stop();
    wss.close();
    users.close();
  });
  return app;
}

// Doğrudan çalıştırıldıysa dinlemeye başla (testler sadece buildServer'ı içe aktarır).
// pathToFileURL: yol Türkçe karakter içerirse import.meta.url'de kodlanmış (%C4%B0) olur
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const app = buildServer();
  app.listen({ port: PORT, host: '0.0.0.0' });
}
