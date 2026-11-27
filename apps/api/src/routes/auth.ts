import { Router } from 'express';
import argon2 from 'argon2';
import { OAuth2Client } from 'google-auth-library';
import { deleteAccountSchema, googleSchema, loginSchema, registerSchema } from '@twyne/shared';
import { env } from '../config/env';
import { asyncHandler, badRequest, conflict, forbidden, unauthorized } from '../lib/errors';
import { sha256 } from '../lib/ids';
import { deleteAccount } from '../lib/account';
import { clearSessionCookies, REFRESH_COOKIE, setAccessCookie, startSession } from '../lib/session';
import { signSocketToken } from '../lib/tokens';
import { toMe } from '../lib/serialize';
import { requireAuth } from '../middleware/auth';
import { authLimiter, registerLimiter } from '../middleware/rateLimit';
import { validate } from '../middleware/validate';
import { RefreshToken } from '../models/Social';
import { User, type UserDoc } from '../models/User';

export const authRouter = Router();

const ARGON: argon2.Options = { type: argon2.argon2id, memoryCost: 19456, timeCost: 2, parallelism: 1 };
// Burned on unknown emails so response time doesn't reveal which accounts exist.
const DUMMY_HASH = await argon2.hash('twyne-timing-equaliser', ARGON);

const google = env.GOOGLE_CLIENT_ID ? new OAuth2Client(env.GOOGLE_CLIENT_ID) : null;

async function applyReferral(user: UserDoc, ref?: string) {
  if (!ref) return;
  const inviter = await User.findOne({ inviteCode: ref.toUpperCase() }).select('_id').lean();
  if (inviter && String(inviter._id) !== String(user._id)) {
    user.referredBy = inviter._id;
    await user.save();
    const { notify } = await import('../lib/notify');
    await notify(inviter._id, 'invite_joined', { actorId: user._id, data: { inviteeName: user.name } });
  }
}

authRouter.post(
  '/register',
  registerLimiter,
  validate(registerSchema),
  asyncHandler(async (req, res) => {
    const { email, password, name, ref } = req.body as ReturnType<typeof registerSchema.parse>;
    if (await User.exists({ email })) throw conflict('An account with that email already exists', 'EMAIL_TAKEN');

    const user = await User.create({
      email,
      name,
      passwordHash: await argon2.hash(password, ARGON),
      role: env.adminEmails.includes(email) ? 'admin' : 'user',
    });
    await applyReferral(user, ref);
    await startSession(req, res, String(user._id));
    res.status(201).json({ user: toMe(user, { hasPassword: true }) });
  }),
);

authRouter.post(
  '/login',
  authLimiter,
  validate(loginSchema),
  asyncHandler(async (req, res) => {
    const { email, password } = req.body as ReturnType<typeof loginSchema.parse>;
    const user = await User.findOne({ email }).select('+passwordHash');
    const ok = await argon2.verify(user?.passwordHash ?? DUMMY_HASH, password).catch(() => false);
    if (!user || !user.passwordHash || !ok) throw unauthorized('Email or password is incorrect', 'BAD_CREDENTIALS');

    if (argon2.needsRehash(user.passwordHash, ARGON)) {
      user.passwordHash = await argon2.hash(password, ARGON);
      await user.save();
    }
    await startSession(req, res, String(user._id));
    res.json({ user: toMe(user) });
  }),
);

authRouter.post(
  '/google',
  authLimiter,
  validate(googleSchema),
  asyncHandler(async (req, res) => {
    if (!google) throw badRequest('Google sign-in is not configured', 'GOOGLE_DISABLED');
    const { credential, ref } = req.body as ReturnType<typeof googleSchema.parse>;

    const ticket = await google
      .verifyIdToken({ idToken: credential, audience: env.GOOGLE_CLIENT_ID })
      .catch(() => null);
    const payload = ticket?.getPayload();
    if (!payload?.sub || !payload.email || !payload.email_verified) {
      throw unauthorized('Google could not verify your account', 'GOOGLE_FAILED');
    }

    const email = payload.email.toLowerCase();
    let user = await User.findOne({ $or: [{ googleId: payload.sub }, { email }] }).select('+passwordHash');
    let created = false;
    if (!user) {
      user = await User.create({
        email,
        googleId: payload.sub,
        name: (payload.name ?? email.split('@')[0] ?? 'Friend').slice(0, 40),
        role: env.adminEmails.includes(email) ? 'admin' : 'user',
      });
      created = true;
    } else if (!user.googleId) {
      user.googleId = payload.sub;
      await user.save();
    }
    if (created) await applyReferral(user, ref);

    await startSession(req, res, String(user._id));
    res.status(created ? 201 : 200).json({ user: toMe(user) });
  }),
);

/** Rotates the refresh token. Reuse of a revoked token revokes the whole family. */
authRouter.post(
  '/refresh',
  asyncHandler(async (req, res) => {
    const token = (req.cookies as Record<string, string> | undefined)?.[REFRESH_COOKIE];
    if (!token) throw unauthorized('No session', 'NO_REFRESH');

    const row = await RefreshToken.findOne({ tokenHash: sha256(token) });
    if (!row) {
      clearSessionCookies(res);
      throw unauthorized('Session ended', 'NO_REFRESH');
    }
    if (row.revokedAt || row.expiresAt.getTime() < Date.now()) {
      if (row.revokedAt) await RefreshToken.updateMany({ user: row.user, revokedAt: null }, { $set: { revokedAt: new Date() } });
      clearSessionCookies(res);
      throw unauthorized('Session ended', 'NO_REFRESH');
    }

    const exists = await User.exists({ _id: row.user });
    if (!exists) {
      clearSessionCookies(res);
      throw unauthorized('Account not found', 'NO_REFRESH');
    }

    row.revokedAt = new Date();
    await row.save();
    await startSession(req, res, String(row.user));
    res.json({ ok: true });
  }),
);

authRouter.post(
  '/logout',
  asyncHandler(async (req, res) => {
    const token = (req.cookies as Record<string, string> | undefined)?.[REFRESH_COOKIE];
    if (token) await RefreshToken.updateOne({ tokenHash: sha256(token) }, { $set: { revokedAt: new Date() } });
    clearSessionCookies(res);
    res.json({ ok: true });
  }),
);

authRouter.get(
  '/me',
  requireAuth,
  asyncHandler(async (req, res) => {
    res.json({ user: toMe(req.user!) });
  }),
);

/** Short-lived ticket for the WebSocket handshake (cookies may be cross-site for the socket host). */
authRouter.get(
  '/socket-token',
  requireAuth,
  asyncHandler(async (req, res) => {
    res.json({ token: signSocketToken(String(req.user!._id)) });
  }),
);

authRouter.post(
  '/delete-account',
  requireAuth,
  authLimiter,
  validate(deleteAccountSchema),
  asyncHandler(async (req, res) => {
    const user = req.user!;
    const { password } = req.body as ReturnType<typeof deleteAccountSchema.parse>;
    if (user.passwordHash) {
      const ok = password ? await argon2.verify(user.passwordHash, password).catch(() => false) : false;
      if (!ok) throw forbidden('Password is incorrect', 'BAD_CREDENTIALS');
    }
    await deleteAccount(user);
    clearSessionCookies(res);
    res.json({ ok: true });
  }),
);

// Re-issue the access cookie when only the refresh token is valid is handled by /refresh above.
export { setAccessCookie };
