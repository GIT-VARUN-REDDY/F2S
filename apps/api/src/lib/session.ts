import type { CookieOptions, Request, Response } from 'express';
import { env } from '../config/env';
import { RefreshToken } from '../models/Social';
import { randomToken, sha256 } from './ids';
import { signAccessToken } from './tokens';

export const ACCESS_COOKIE = 'pairzee_at';
export const REFRESH_COOKIE = 'pairzee_rt';

const base: CookieOptions = {
  httpOnly: true,
  secure: env.cookieSecure,
  sameSite: env.COOKIE_SAMESITE,
  ...(env.COOKIE_DOMAIN ? { domain: env.COOKIE_DOMAIN } : {}),
};

const DAY = 86_400_000;

export function setAccessCookie(res: Response, userId: string) {
  res.cookie(ACCESS_COOKIE, signAccessToken(userId), { ...base, path: '/', maxAge: env.REFRESH_TTL_DAYS * DAY });
}

/** Creates a refresh token row and sets both auth cookies. */
export async function startSession(req: Request, res: Response, userId: string) {
  const token = randomToken();
  await RefreshToken.create({
    user: userId,
    tokenHash: sha256(token),
    expiresAt: new Date(Date.now() + env.REFRESH_TTL_DAYS * DAY),
    userAgent: req.get('user-agent')?.slice(0, 300),
    ip: req.ip,
  });
  setAccessCookie(res, userId);
  res.cookie(REFRESH_COOKIE, token, { ...base, path: '/api/auth', maxAge: env.REFRESH_TTL_DAYS * DAY });
}

export function clearSessionCookies(res: Response) {
  const { maxAge: _m, ...opts } = base as CookieOptions & { maxAge?: number };
  res.clearCookie(ACCESS_COOKIE, { ...opts, path: '/' });
  res.clearCookie(REFRESH_COOKIE, { ...opts, path: '/api/auth' });
}
