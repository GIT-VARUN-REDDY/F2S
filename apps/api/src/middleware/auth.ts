import type { NextFunction, Request, Response } from 'express';
import { User, type UserDoc } from '../models/User';
import { forbidden, unauthorized } from '../lib/errors';
import { ACCESS_COOKIE } from '../lib/session';
import { verifyAccessToken } from '../lib/tokens';

declare module 'express-serve-static-core' {
  interface Request {
    user?: UserDoc;
  }
}

const LAST_ACTIVE_WRITE_MS = 60_000;

export async function requireAuth(req: Request, _res: Response, next: NextFunction) {
  try {
    const header = req.get('authorization');
    const token: string | undefined =
      (req.cookies as Record<string, string> | undefined)?.[ACCESS_COOKIE] ??
      (header?.startsWith('Bearer ') ? header.slice(7) : undefined);
    if (!token) throw unauthorized();

    const { sub } = verifyAccessToken(token);
    const user = await User.findById(sub).select('+passwordHash');
    if (!user) throw unauthorized('Account not found', 'INVALID_TOKEN');

    // Cheap "active" heartbeat: at most one write per minute per user.
    if (Date.now() - user.lastActiveAt.getTime() > LAST_ACTIVE_WRITE_MS) {
      user.lastActiveAt = new Date();
      void User.updateOne({ _id: user._id }, { $set: { lastActiveAt: user.lastActiveAt } }).exec();
    }

    req.user = user;
    next();
  } catch (err) {
    next(err);
  }
}

export const requireOnboarded = (req: Request, _res: Response, next: NextFunction) => {
  if (!req.user?.onboarded) return next(forbidden('Finish setting up your profile first', 'NOT_ONBOARDED'));
  next();
};

export const requirePaired = (req: Request, _res: Response, next: NextFunction) => {
  if (!req.user?.pairId) return next(forbidden('You need a pair for this', 'NOT_PAIRED'));
  next();
};

export const requireAdmin = (req: Request, _res: Response, next: NextFunction) => {
  if (req.user?.role !== 'admin') return next(forbidden('Admins only'));
  next();
};
