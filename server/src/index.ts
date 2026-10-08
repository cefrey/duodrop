import Fastify from 'fastify';
import { WebSocketServer } from 'ws';
import { SqliteUserStore, User } from './auth/users.js';
import { signSession, verifyGoogleIdToken, verifySession } from './auth/tokens.js';
import { Hub } from './net/hub.js';
import { FriendStore } from './social/friends.js';

const PORT = Number(process.env.PORT ?? 8080);
const JWT_SECRET = process.env.JWT_SECRET ?? (process.env.NODE_ENV === 'production' ? '' : 'dev-secret');
const GOOGLE_CLIENT_IDS = (process.env.GOOGLE_CLIENT_IDS ?? '').split(',').filter(Boolean);
const DEV_AUTH = process.env.DEV_AUTH === '1';
const DIAMOND_PERMILLE = Number(process.env.DIAMOND_PERMILLE ?? 30);
const DB_PATH = process.env.DB_PATH ?? 'data/duodrop.db';

if (!JWT_SECRET) throw new Error('JWT_SECRET gerekli');

export function buildServer(opts: { dbPath?: string } = {}) {
  const users = new SqliteUserStore(opts.dbPath ?? DB_PATH);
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
  const app = Fastify({ logger: true });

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
    app.post<{ Body: { name?: string } }>('/auth/dev', async (req, reply) => {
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

  app.get('/health', async () => ({ ok: true }));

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
    const url = new URL(req.url ?? '', 'http://x');
    const user = url.pathname === '/ws' ? await authUser(url.searchParams.get('token')) : undefined;
    if (!user) {
      socket.write('HTTP/1.1 401 Unauthorized\r\n\r\n');
      return socket.destroy();
    }
    wss.handleUpgrade(req, socket, head, (ws) => {
      const send = (m: object) => ws.readyState === ws.OPEN && ws.send(JSON.stringify(m));
      hub.connect(user, send);
      ws.on('message', (data) => {
        try {
          hub.handle(user, JSON.parse(data.toString()));
        } catch {
          send({ t: 'error', code: 'bad_json', msg: 'Geçersiz JSON' });
        }
      });
      ws.on('close', () => hub.disconnect(user, send));
    });
  });

  hub.startPairing();
  app.addHook('onClose', async () => {
    hub.stop();
    wss.close();
    users.close();
  });
  return app;
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const app = buildServer();
  app.listen({ port: PORT, host: '0.0.0.0' });
}
