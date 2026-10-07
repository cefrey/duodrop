import { OAuth2Client } from 'google-auth-library';
import jwt from 'jsonwebtoken';

export interface GoogleProfile {
  sub: string;
  name: string;
  picture?: string;
}

const googleClient = new OAuth2Client();

/**
 * Mobil uygulamanın google_sign_in ile aldığı ID token'ı doğrular.
 * audience: Android / iOS / web OAuth client ID'leri (GOOGLE_CLIENT_IDS, virgülle ayrılmış).
 */
export async function verifyGoogleIdToken(idToken: string, audience: string[]): Promise<GoogleProfile> {
  const ticket = await googleClient.verifyIdToken({ idToken, audience });
  const p = ticket.getPayload();
  if (!p?.sub) throw new Error('invalid google token');
  return { sub: p.sub, name: p.name ?? p.email ?? 'Oyuncu', picture: p.picture };
}

export function signSession(userId: string, secret: string): string {
  return jwt.sign({ sub: userId }, secret, { expiresIn: '30d' });
}

export function verifySession(token: string, secret: string): string {
  const p = jwt.verify(token, secret);
  if (typeof p === 'string' || !p.sub) throw new Error('invalid session');
  return p.sub;
}
