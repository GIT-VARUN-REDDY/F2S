import type { NextFunction, Request, Response } from 'express';
import { env } from '../config/env';
import { logger } from '../config/logger';
import { makeActivityHeartbeat } from '../lib/activity-heartbeat';
import { User, type UserDoc } from '../models/User';
import { forbidden, unauthorized } from '../lib/errors';
import { ACCESS_COOKIE } from '../lib/session';
import { verifyAccessToken } from '../lib/tokens';
import { PROFILE_PHOTO_REQUIRED_MESSAGE, profilePhotoRequired } from '../lib/profile-face-policy';

declare module 'express-serve-static-core' {
  interface Request {
    user?: UserDoc;
  }
}

const noteActivity = makeActivityHeartbeat(() => logger.debug('HTTP activity heartbeat failed'));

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

    // Auto-promote accounts listed in ADMIN_EMAILS even if they registered before it was set.
    if (user.role !== 'admin' && env.adminEmails.includes(user.email.toLowerCase())) {
      user.role = 'admin';
      await User.updateOne({ _id: user._id }, { $set: { role: 'admin' } }).exec();
    }

    // Only a valid account reaches here. A best-effort presence write must not
    // hold up the request, or overwrite a newer socket ping/logout timestamp.
    noteActivity(String(user._id), user.lastActiveAt, new Date(), (observed, current) =>
      User.updateOne({ _id: user._id, lastActiveAt: observed }, { $set: { lastActiveAt: current } }).exec());

    req.user = user;
    next();
  } catch (err) {
    next(err);
  }
}

export const requireProfilePhoto = (req: Request, _res: Response, next: NextFunction) => {
  if (req.user && profilePhotoRequired(req.user)) {
    return next(forbidden(PROFILE_PHOTO_REQUIRED_MESSAGE, 'PROFILE_PHOTO_REQUIRED'));
  }
  next();
};

export const requireOnboarded = (req: Request, res: Response, next: NextFunction) => {
  if (!req.user?.onboarded) return next(forbidden('Finish setting up your profile first', 'NOT_ONBOARDED'));
  requireProfilePhoto(req, res, next);
};

export const requirePaired = (req: Request, res: Response, next: NextFunction) => {
  if (!req.user?.pairId) return next(forbidden('You need a pair for this', 'NOT_PAIRED'));
  requireProfilePhoto(req, res, next);
};

export const requireAdmin = (req: Request, _res: Response, next: NextFunction) => {
  if (req.user?.role !== 'admin') return next(forbidden('Admins only'));
  next();
};
