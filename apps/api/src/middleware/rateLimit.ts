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

export const apiLimiter = make(60_000, 240, 'Too many requests. Please slow down.');

/** Credential endpoints: strict, and failed attempts count double via `skipSuccessfulRequests`. */
export const authLimiter = make(15 * 60_000, 20, 'Too many attempts. Try again in a few minutes.', {
  skipSuccessfulRequests: true,
});
export const registerLimiter = make(60 * 60_000, 10, 'Too many sign-ups from this network. Try again later.');

export const uploadLimiter = make(60 * 60_000, 60, 'Upload limit reached. Try again later.', { keyGenerator: keyByUserOrIp });
export const pairRequestLimiter = make(60 * 60_000, 40, 'You have sent a lot of requests. Take a breather.', { keyGenerator: keyByUserOrIp });
export const reportLimiter = make(60 * 60_000, 20, 'Too many reports submitted.', { keyGenerator: keyByUserOrIp });
