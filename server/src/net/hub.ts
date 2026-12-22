import { randomUUID } from 'node:crypto';
import type { Mode } from '../game/engine.js';
import type { Progress, User, UserStore } from '../auth/users.js';
import { Match, MatchResult, Send } from '../match/match.js';
import { Matchmaker } from '../match/matchmaker.js';
import { KeyedLimiter } from './ratelimit.js';
import type { FriendStore, PublicUser, RequestResult } from '../social/friends.js';

const MODES = new Set<Mode>(['versus', 'coop']);

/** Davet cevaplanmazsa düşer */
export const INVITE_TTL_MS = 30_000;

export type Presence = 'online' | 'playing' | 'offline';

export interface HubOptions {
  users: UserStore;
  friends: FriendStore;
  diamondPermille?: number;
  /** Maç sonucunu kalıcı kaydeder; dönen ilerleme oyunculara `progress` olarak iletilir */
  onMatchEnd?: (r: MatchResult) => Promise<Progress[] | void> | void;
}

interface Invite {
  id: string;
  from: User;
  to: User;
  mode: Mode;
  timer: NodeJS.Timeout;
}

const REQUEST_MSG: Record<RequestResult, string> = {
  sent: 'Arkadaşlık isteği gönderildi',
  accepted: 'Artık arkadaşsınız!',
  already: 'Zaten arkadaşsınız ya da istek bekliyor',
  blocked: 'İstek gönderilemedi',
  self: 'Kendini ekleyemezsin',
  limit: 'Arkadaş sınırına ulaştın',
};

/** Bağlı oyuncuları, eşleştiriciyi, aktif maçları, arkadaşlığı ve davetleri bir araya getirir. */
export class Hub {
  private conns = new Map<string, { user: User; send: Send; close?: () => void }>();
  private matchByUser = new Map<string, Match>();
  private invites = new Map<string, Invite>();
  private friendAdds = new KeyedLimiter(10 / 60, 10);
  private pairTimer?: NodeJS.Timeout;
  private stopped = false;

  constructor(
    private readonly opts: HubOptions,
    readonly matchmaker = new Matchmaker(),
  ) {}

  startPairing(intervalMs = 1000) {
    this.pairTimer = setInterval(() => this.runPairing(), intervalMs);
  }

  stop() {
    this.stopped = true;
    clearInterval(this.pairTimer);
    for (const inv of this.invites.values()) clearTimeout(inv.timer);
    this.invites.clear();
  }

  runPairing() {
    for (const [a, b] of this.matchmaker.pair()) this.startMatch(a.mode, a.user, b.user);
  }

  /** `close`: bağlantıyı sunucu tarafından kapatır (aynı hesap başka yerden bağlanınca) */
  connect(user: User, send: Send, close?: () => void) {
    // Aynı hesapla ikinci bağlantı gelirse eskisini düşür
    const prev = this.conns.get(user.id);
    if (prev) {
      prev.send({ t: 'error', code: 'replaced', msg: 'Başka bir cihazdan bağlanıldı' });
      prev.close?.();
    }
    this.conns.set(user.id, { user, send, close });
    send({ t: 'hello', user });
    this.matchByUser.get(user.id)?.reconnect(user.id, send);
    this.sendFriends(user.id);
    if (!prev) this.notifyPresence(user.id);
  }

  disconnect(user: User, send: Send) {
    const cur = this.conns.get(user.id);
    if (cur?.send !== send || this.stopped) return; // zaten yeni bağlantıyla değiştirildi / sunucu kapanıyor
    this.conns.delete(user.id);
    this.matchmaker.remove(user.id);
    this.matchByUser.get(user.id)?.disconnect(user.id);
    this.endInvitesOf(user.id, 'unavailable');
    this.notifyPresence(user.id);
  }

  presence(userId: string): Presence {
    if (this.matchByUser.has(userId)) return 'playing';
    return this.conns.has(userId) ? 'online' : 'offline';
  }

  /** `from`: mesajın geldiği bağlantı; yerine yenisi geçtiyse mesaj yok sayılır */
  handle(user: User, msg: any, from?: Send) {
    const send = this.conns.get(user.id)?.send;
    if (!send || (from && from !== send) || this.stopped || typeof msg !== 'object' || msg === null) return;
    const match = this.matchByUser.get(user.id);
    const err = (code: string, m: string) => send({ t: 'error', code, msg: m });
    const other = typeof msg.userId === 'string' ? msg.userId : '';

    switch (msg.t) {
      case 'ping':
        return send({ t: 'pong' });
      case 'input':
        return match?.input(user.id, Number(msg.seq) || 0, String(msg.a));
      case 'leave':
        this.matchmaker.remove(user.id);
        return match?.leave(user.id);
      case 'queue':
      case 'createRoom':
      case 'joinRoom': {
        if (match) return err('in_match', 'Zaten bir maçtasın');
        if (msg.t === 'joinRoom') {
          const room = this.matchmaker.takeRoom(String(msg.code ?? ''), user.id);
          if (!room) return err('room_not_found', 'Oda bulunamadı');
          if (!this.conns.has(room.host.id)) return err('room_not_found', 'Oda sahibi çevrimdışı');
          this.matchmaker.remove(user.id);
          return this.startMatch(room.mode, room.host, user);
        }
        if (!MODES.has(msg.mode)) return err('bad_mode', 'Geçersiz mod');
        this.endInvitesOf(user.id, 'cancelled', true);
        if (msg.t === 'queue') {
          this.matchmaker.enqueue(user, msg.mode);
          return send({ t: 'queued', mode: msg.mode });
        }
        const room = this.matchmaker.createRoom(user, msg.mode);
        return send({ t: 'roomCreated', code: room.code, mode: room.mode });
      }
      case 'cancelQueue':
        return this.matchmaker.remove(user.id);

      // --- Arkadaşlar
      case 'friends':
        return this.sendFriends(user.id);
      case 'friendAdd':
        // Arkadaş kodu tahminini zorlaştırmak için dakikada 10 deneme
        if (!this.friendAdds.take(user.id)) return err('rate_limited', 'Çok fazla deneme, biraz bekle');
        return void this.friendAdd(user, msg);
      case 'friendRespond': {
        if (!this.opts.friends.respond(user.id, other, msg.accept === true)) return err('no_request', 'İstek bulunamadı');
        return this.friendsChanged(user.id, other);
      }
      case 'friendRemove':
        this.opts.friends.remove(user.id, other);
        return this.friendsChanged(user.id, other);
      case 'block':
        this.opts.friends.block(user.id, other);
        this.endInvitesBetween(user.id, other);
        return this.friendsChanged(user.id, other);

      // --- Davetler
      case 'invite':
        return this.invite(user, other, msg.mode);
      case 'inviteRespond':
        return this.inviteRespond(user, String(msg.id ?? ''), msg.accept === true);
      case 'inviteCancel':
        return this.endInvitesOf(user.id, 'cancelled', true);
      default:
        return err('unknown', `Bilinmeyen mesaj: ${msg.t}`);
    }
  }

  private async friendAdd(user: User, msg: any) {
    const send = this.conns.get(user.id)?.send;
    let target: User | undefined;
    if (typeof msg.code === 'string') target = await this.opts.users.findByFriendCode(msg.code);
    else if (typeof msg.userId === 'string') target = await this.opts.users.get(msg.userId);
    if (!target) return send?.({ t: 'friendResult', result: 'not_found', msg: 'Bu kodla oyuncu bulunamadı' });
    const result = this.opts.friends.request(user.id, target.id);
    send?.({ t: 'friendResult', result, name: target.displayName, msg: REQUEST_MSG[result] });
    if (result === 'sent' || result === 'accepted') this.friendsChanged(user.id, target.id);
    if (result === 'sent') {
      this.conns.get(target.id)?.send({ t: 'friendRequest', from: this.pub(user) });
    }
  }

  private invite(user: User, toId: string, mode: Mode) {
    const send = this.conns.get(user.id)!.send;
    const fail = (msg: string) => send({ t: 'error', code: 'invite_failed', msg });
    if (!MODES.has(mode)) return fail('Geçersiz mod');
    if (this.opts.friends.relation(user.id, toId) !== 'friends') return fail('Sadece arkadaşlarını davet edebilirsin');
    if (this.matchByUser.has(user.id)) return fail('Zaten bir maçtasın');
    const to = this.conns.get(toId);
    if (!to) return fail('Arkadaşın çevrimdışı');
    if (this.matchByUser.has(toId)) return fail('Arkadaşın şu an maçta');

    // Tek bekleyen davet: yenisi eskisini iptal eder; kuyruktaysa kuyruktan çık
    this.endInvitesOf(user.id, 'cancelled', true);
    this.matchmaker.remove(user.id);
    const id = randomUUID();
    const timer = setTimeout(() => this.endInvite(id, 'expired'), INVITE_TTL_MS);
    this.invites.set(id, { id, from: user, to: to.user, mode, timer });
    send({ t: 'inviteSent', id, to: this.pub(to.user), mode, ttlMs: INVITE_TTL_MS });
    to.send({ t: 'invite', id, from: this.pub(user), mode, ttlMs: INVITE_TTL_MS });
  }

  private inviteRespond(user: User, id: string, accept: boolean) {
    const inv = this.invites.get(id);
    if (!inv || inv.to.id !== user.id) {
      return this.conns.get(user.id)?.send({ t: 'error', code: 'invite_failed', msg: 'Davet artık geçerli değil' });
    }
    if (!accept) return this.endInvite(id, 'declined');
    if (!this.conns.has(inv.from.id) || this.matchByUser.has(inv.from.id) || this.matchByUser.has(user.id)) {
      return this.endInvite(id, 'unavailable');
    }
    this.endInvite(id, 'accepted');
    this.matchmaker.remove(user.id);
    this.matchmaker.remove(inv.from.id);
    this.startMatch(inv.mode, inv.from, user);
  }

  /** Daveti kapatır ve iki tarafa bildirir */
  private endInvite(id: string, reason: 'declined' | 'cancelled' | 'expired' | 'unavailable' | 'accepted') {
    const inv = this.invites.get(id);
    if (!inv) return;
    clearTimeout(inv.timer);
    this.invites.delete(id);
    for (const u of [inv.from, inv.to]) this.conns.get(u.id)?.send({ t: 'inviteEnded', id, reason });
  }

  /** Kullanıcının dahil olduğu davetleri kapatır; `sentOnly` ise sadece gönderdikleri */
  private endInvitesOf(userId: string, reason: 'cancelled' | 'unavailable', sentOnly = false) {
    for (const inv of [...this.invites.values()]) {
      if (inv.from.id === userId || (!sentOnly && inv.to.id === userId)) this.endInvite(inv.id, reason);
    }
  }

  private endInvitesBetween(x: string, y: string) {
    for (const inv of [...this.invites.values()]) {
      const ids = [inv.from.id, inv.to.id];
      if (ids.includes(x) && ids.includes(y)) this.endInvite(inv.id, 'unavailable');
    }
  }

  private pub(u: User): PublicUser {
    return { id: u.id, name: u.displayName, level: u.level };
  }

  /** Arkadaş listesini (çevrimiçi durumlarıyla) gönderir */
  private sendFriends(userId: string) {
    const conn = this.conns.get(userId);
    if (!conn) return;
    const f = this.opts.friends;
    const l = f.list(userId);
    const withStatus = <T extends PublicUser>(u: T) => ({ ...u, status: this.presence(u.id) });
    conn.send({
      t: 'friends',
      friendCode: conn.user.friendCode,
      friends: l.friends.map(withStatus),
      incoming: l.incoming,
      outgoing: l.outgoing,
      recent: f.recent(userId).map(withStatus),
    });
  }

  private friendsChanged(a: string, b: string) {
    this.sendFriends(a);
    this.sendFriends(b);
  }

  /** Arkadaşlara çevrimiçi / maçta / çevrimdışı değişikliğini bildirir */
  private notifyPresence(userId: string) {
    const status = this.presence(userId);
    for (const id of this.opts.friends.friendIds(userId)) {
      this.conns.get(id)?.send({ t: 'presence', userId, status });
    }
  }

  private async afterMatch(r: MatchResult) {
    try {
      const progress = await this.opts.onMatchEnd?.(r);
      for (const p of progress ?? []) {
        const conn = this.conns.get(p.userId);
        if (!conn) continue;
        Object.assign(conn.user, p.user); // eşleştirme güncel level'ı kullansın
        conn.send({ t: 'progress', ...p });
      }
    } catch (e) {
      console.error('maç sonucu kaydedilemedi', e);
    }
    // "Son oynadıkların" listesi güncellensin
    for (const p of r.players) this.sendFriends(p.userId);
  }

  private startMatch(mode: Mode, a: User, b: User) {
    const ca = this.conns.get(a.id);
    const cb = this.conns.get(b.id);
    if (!ca || !cb) return;
    const match = new Match(
      mode,
      ca,
      cb,
      (r) => {
        for (const id of match.userIds) {
          this.matchByUser.delete(id);
          this.notifyPresence(id);
        }
        void this.afterMatch(r);
      },
      { diamondPermille: this.opts.diamondPermille },
    );
    this.matchByUser.set(a.id, match);
    this.matchByUser.set(b.id, match);
    for (const id of [a.id, b.id]) {
      this.endInvitesOf(id, 'unavailable');
      this.notifyPresence(id);
    }
    match.start();
  }
}
