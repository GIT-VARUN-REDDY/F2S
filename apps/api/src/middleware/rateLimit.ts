import { rateLimit, type Options } from 'express-rate-limit';
import type { Request } from 'express';
import { env } from '../config/env';

const make = (windowMs: number, limit: number, message: string, extra: Partial<Options> = {}) =>
  rateLimit({
    windowMs,
    limit,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    skip: () => env.NODE_ENV === 'test',
    message: { error: { code: 'RATE_LIMITED', message } },
    ...extra,
  });

const keyByUserOrIp = (req: Request) => (req.user ? `u:${req.user._id}` : `ip:${req.ip}`);
const keyByEmail = (req: Request) => {
  const email = typeof req.body?.email === 'string' ? req.body.email.trim().toLowerCase() : '';
  return email ? `e:${email}` : `ip:${req.ip}`;
};

export const apiLimiter = make(60_000, 240, 'Too many requests. Please slow down.');

/** Credential endpoints: strict, and failed attempts count double via `skipSuccessfulRequests`. */
export const authLimiter = make(15 * 60_000, 20, 'Too many attempts. Try again in a few minutes.', {
  skipSuccessfulRequests: true,
});
export const accountAuthLimiter = make(15 * 60_000, 12, 'Too many attempts for this account. Try again later.', {
  skipSuccessfulRequests: true,
  keyGenerator: keyByEmail,
});
export const registerLimiter = make(60 * 60_000, 10, 'Too many sign-ups from this network. Try again later.');

export const uploadLimiter = make(60 * 60_000, 60, 'Upload limit reached. Try again later.', { keyGenerator: keyByUserOrIp });
export const availabilityLimiter = make(60_000, 40, 'Too many availability changes. Take a break.', {
  keyGenerator: keyByUserOrIp,
  skip: (req) => env.NODE_ENV === 'test' || req.body?.minutes === null,
});
export const pairRequestLimiter = make(60 * 60_000, 40, 'You have sent a lot of requests. Take a breather.', { keyGenerator: keyByUserOrIp });
export const swipeLimiter = make(15 * 60_000, 200, 'Slow down on swiping for a moment.', { keyGenerator: keyByUserOrIp });
export const pushLimiter = make(15 * 60_000, 30, 'Too many notification registration updates.', { keyGenerator: keyByUserOrIp });
export const adminLimiter = make(15 * 60_000, 60, 'Moderator rate limit reached.', { keyGenerator: keyByUserOrIp });
export const reportLimiter = make(60 * 60_000, 20, 'Too many reports submitted.', { keyGenerator: keyByUserOrIp });

export const chatSendLimiter = make(60_000, 45, 'Too many messages. Please slow down.', { keyGenerator: keyByUserOrIp });

export const growthInviteIssueLimiter = make(60 * 60_000, 12, 'Too many invite codes created. Try again later.', { keyGenerator: keyByUserOrIp });
export const growthInviteRedeemLimiter = make(60 * 60_000, 20, 'Too many invite attempts. Try again later.', { keyGenerator: keyByUserOrIp });

export const profileFaceUploadLimiter = make(15 * 60_000, 16, 'Too many photo checks. Try again in a few minutes.', {
  keyGenerator: keyByUserOrIp,
  skip: () => env.NODE_ENV === 'test' || !env.PROFILE_FACE_GATE_ENABLED,
});
