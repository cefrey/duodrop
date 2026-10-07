import { randomUUID } from 'node:crypto';

export interface User {
  id: string;
  provider: 'google' | 'dev';
  providerSub: string;
  displayName: string;
  avatarUrl?: string;
  level: number;
  xp: number;
}

/** Kalıcı depolama arayüzü. Şimdilik bellekte; Postgres/Prisma bunu uygulayacak. */
export interface UserStore {
  upsertByProvider(p: Pick<User, 'provider' | 'providerSub' | 'displayName' | 'avatarUrl'>): Promise<User>;
  get(id: string): Promise<User | undefined>;
}

export class MemoryUserStore implements UserStore {
  private byId = new Map<string, User>();
  private byProvider = new Map<string, User>();

  async upsertByProvider(p: Pick<User, 'provider' | 'providerSub' | 'displayName' | 'avatarUrl'>): Promise<User> {
    const key = `${p.provider}:${p.providerSub}`;
    let u = this.byProvider.get(key);
    if (u) {
      u.displayName = p.displayName;
      u.avatarUrl = p.avatarUrl;
      return u;
    }
    // Rastgele kimlik: sunucu yeniden başlayınca eski token'lar başka kullanıcıya denk gelmesin
    u = { id: randomUUID(), ...p, level: 1, xp: 0 };
    this.byId.set(u.id, u);
    this.byProvider.set(key, u);
    return u;
  }

  async get(id: string) {
    return this.byId.get(id);
  }
}
