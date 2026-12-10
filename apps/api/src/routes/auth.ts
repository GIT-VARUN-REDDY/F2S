import { z } from 'zod';
import crypto from 'node:crypto';
import { Router } from 'express';
import argon2 from 'argon2';
import { OAuth2Client } from 'google-auth-library';
import { deleteAccountSchema, forgotPasswordSchema, googleSchema, loginSchema, registerSchema, resendVerificationSchema, resetPasswordSchema, verifyEmailSchema } from '@f2s/shared';
import { env } from '../config/env';
import { logger } from '../config/logger';
import { resetPasswordTemplate, sendEmail, verifyEmailTemplate } from '../lib/email';
import { asyncHandler, badRequest, conflict, forbidden, unauthorized } from '../lib/errors';
import { sha256 } from '../lib/ids';
import { consumeEmailSignInCode, sendEmailSignInCode } from '../lib/email-sign-in';
import { deleteAccount } from '../lib/account';
import { clearSessionCookies, REFRESH_COOKIE, setAccessCookie, startSession } from '../lib/session';
import { signSocketToken } from '../lib/tokens';
import { toMe } from '../lib/serialize';
import { requireAuth, requireProfilePhoto } from '../middleware/auth';
import { antiBotGuard } from '../middleware/antiBot';
import { accountAuthLimiter, authLimiter, registerLimiter } from '../middleware/rateLimit';
import { validate } from '../middleware/validate';
import { RefreshToken } from '../models/Social';
import { User, type UserDoc } from '../models/User';

export const authRouter = Router();

const isMobileClient = (req: { get(h: string): string | undefined }) =>
  req.get('x-client-platform')?.toLowerCase() === 'mobile';

function extractRefreshToken(req: { cookies?: Record<string, string>; body?: Record<string, unknown>; get(h: string): string | undefined }): string | undefined {
  const fromCookie = req.cookies?.[REFRESH_COOKIE];
  if (fromCookie) return fromCookie;
  const fromBody = typeof req.body?.refreshToken === 'string' ? req.body.refreshToken : undefined;
  const fromHeader = req.get('x-refresh-token');
  return fromBody || fromHeader || undefined;
}

const ARGON: argon2.Options = { type: argon2.argon2id, memoryCost: 19456, timeCost: 2, parallelism: 1 };
// Burned on unknown emails so response time doesn't reveal which accounts exist.
let dummyHashPromise: Promise<string> | null = null;
const getDummyHash = () => (dummyHashPromise ??= argon2.hash('pairzee-timing-equaliser', ARGON));

const google = env.GOOGLE_CLIENT_ID
  ? new OAuth2Client(env.GOOGLE_CLIENT_ID, env.GOOGLE_CLIENT_SECRET)
  : null;

interface GoogleIdentity {
  sub: string;
  email: string;
  name?: string;
}

/**
 * Google only honours a redirect URI registered for the client, so an unknown one
 * falls back to the web app's own /auth page instead of being trusted as-is.
 */
function googleRedirectUri(raw?: string): string {
  const origins = env.CLIENT_URL.split(',')
    .map((s) => s.trim().replace(/\/+$/, ''))
    .filter(Boolean);
  const fallback = `${origins[0] ?? 'http://localhost:5173'}/auth`;
  if (!raw) return fallback;
  const trimmed = raw.replace(/\/+$/, '');
  return origins.includes(trimmed.replace(/\/auth$/, '')) ? trimmed : fallback;
}

async function googleIdTokenIdentity(idToken: string): Promise<GoogleIdentity> {
  const ticket = await google!.verifyIdToken({ idToken, audience: env.GOOGLE_CLIENT_ID }).catch(() => null);
  const payload = ticket?.getPayload();
  if (!payload?.sub || !payload.email || !payload.email_verified) {
    throw unauthorized('Google could not verify your account', 'GOOGLE_FAILED');
  }
  return { sub: payload.sub, email: payload.email.toLowerCase(), name: payload.name ?? undefined };
}

/** The redirect flow can hand back an access token instead of an ID token; tokeninfo ties it to our client. */
async function googleAccessTokenIdentity(accessToken: string): Promise<GoogleIdentity> {
  const info = await google!.getTokenInfo(accessToken).catch(() => null);
  if (!info?.sub || !info.email || info.email_verified !== true || info.aud !== env.GOOGLE_CLIENT_ID) {
    throw unauthorized('Google could not verify your account', 'GOOGLE_FAILED');
  }
  return { sub: info.sub, email: info.email.toLowerCase() };
}

async function googleIdentity(input: {
  credential?: string;
  code?: string;
  redirect_uri?: string;
}): Promise<GoogleIdentity> {
  if (!google) throw badRequest('Google sign-in is not configured', 'GOOGLE_DISABLED');

  if (input.code) {
    if (!env.GOOGLE_CLIENT_SECRET) throw badRequest('Google sign-in is not configured', 'GOOGLE_DISABLED');
    const { tokens } = await google
      .getToken({ code: input.code, redirect_uri: googleRedirectUri(input.redirect_uri) })
      .catch(() => ({ tokens: {} as { id_token?: string | null; access_token?: string | null } }));
    if (tokens.id_token) return googleIdTokenIdentity(tokens.id_token);
    if (tokens.access_token) return googleAccessTokenIdentity(tokens.access_token);
    throw unauthorized('Google could not verify your account', 'GOOGLE_FAILED');
  }

  if (!input.credential) throw badRequest('Send a Google credential or authorization code', 'GOOGLE_FAILED');

  const byIdToken = await googleIdTokenIdentity(input.credential).catch(() => null);
  return byIdToken ?? googleAccessTokenIdentity(input.credential);
}

async function applyReferral(user: UserDoc, ref?: string) {
  if (!ref) return;
  const inviter = await User.findOne({ inviteCode: ref.toUpperCase() }).select('_id').lean();
  if (inviter && String(inviter._id) !== String(user._id)) {
    user.referredBy = inviter._id;
    await user.save();
    const { notify } = await import('../lib/notify');
    await notify(inviter._id, 'invite_joined', {
      actorId: user._id,
      data: { inviteeName: user.name },
      push: {
        title: `${user.name} joined Pairzee via your invite`,
        body: 'Say hello in Discover.',
        url: '/discover',
        tag: 'invite',
        channelId: 'general',
        data: { type: 'invite_joined', actorId: String(user._id) },
      },
    });
  }
}

function safeEqual(a: string, b: string) {
  const x = Buffer.from(a);
  const y = Buffer.from(b);
  return x.length === y.length && crypto.timingSafeEqual(x, y);
}

async function issueVerification(user: UserDoc) {
  const token = crypto.randomBytes(32).toString('hex');
  const code = String(crypto.randomInt(100000, 1000000));
  user.verificationToken = sha256(token);
  user.verificationCode = sha256(code);
  user.verificationTokenExpiry = new Date(Date.now() + 24 * 3600 * 1000);
  user.verificationAttempts = 0;
  user.verificationSentAt = new Date();
  await user.save();

  const url = `${env.primaryClientUrl}/signin?token=${token}&email=${encodeURIComponent(user.email)}`;
  const { subject, html } = verifyEmailTemplate(user.name, url, code);
  const sent = await sendEmail({ to: user.email, subject, html });
  if (!sent.ok) logger.warn({ email: user.email, status: sent.status }, 'Verification email not delivered');
}

const RESET_TTL_MIN = 30;
const RESET_COOLDOWN_MS = 60_000;

async function issuePasswordReset(user: UserDoc) {
  const token = crypto.randomBytes(32).toString('hex');
  user.resetToken = sha256(token);
  user.resetTokenExpiry = new Date(Date.now() + RESET_TTL_MIN * 60 * 1000);
  user.resetSentAt = new Date();
  await user.save();

  const url = `${env.primaryClientUrl}/reset-password?token=${token}`;
  const { subject, html } = resetPasswordTemplate(user.name, url, RESET_TTL_MIN);
  const sent = await sendEmail({ to: user.email, subject, html });
  if (!sent.ok) logger.warn({ email: user.email, status: sent.status }, 'Password reset email not delivered');
}

const emailCodeRequest = z.object({
  email: z.string().trim().max(254).email().transform((value) => value.toLowerCase()),
});
const emailCodeVerification = emailCodeRequest.extend({
  code: z.string().regex(/^\d{6}$/),
  ref: z.string().trim().max(40).optional(),
});

authRouter.post('/email/start',
  registerLimiter, antiBotGuard, validate(emailCodeRequest),
  asyncHandler(async (req, res) => {
    const { email } = req.body as z.infer<typeof emailCodeRequest>;
    res.set('Cache-Control', 'no-store');
    await sendEmailSignInCode(email);
    res.json({ ok: true, resendAfterSeconds: 60 });
  }),
);

authRouter.post('/email/verify',
  authLimiter, accountAuthLimiter, antiBotGuard, validate(emailCodeVerification),
  asyncHandler(async (req, res) => {
    const { email, code, ref } = req.body as z.infer<typeof emailCodeVerification>;
    res.set('Cache-Control', 'no-store');
    await consumeEmailSignInCode(email, code);
    // This new path never grants administrative access through email alone.
    if (env.adminEmails.includes(email)) {
      throw forbidden('Use your existing Google sign-in for this account.', 'USE_GOOGLE_SIGN_IN');
    }
    let user = await User.findOne({ email }).select('+passwordHash');
    let created = false;
    if (!user) {
      try {
        user = await User.create({ email, emailVerified: true, name: 'New member', role: 'user' });
        created = true;
      } catch (error) {
        if (!error || typeof error !== 'object' || !('code' in error) || error.code !== 11000) throw error;
        user = await User.findOne({ email }).select('+passwordHash');
        if (!user) throw error;
      }
    }
    if (user.role !== 'user') {
      throw forbidden('Use your existing Google sign-in for this account.', 'USE_GOOGLE_SIGN_IN');
    }
    if (!user.emailVerified) {
      // An unverified password may have been set by somebody without mailbox
      // access. Do not activate that password when the mailbox owner claims it.
      const promoted = await User.findOneAndUpdate({
        _id: user._id, email, emailVerified: false, role: 'user',
      }, { $set: {
        emailVerified: true, passwordHash: null, resetToken: '',
        resetTokenExpiry: null, resetSentAt: null, verificationToken: '',
        verificationCode: '', verificationTokenExpiry: null, verificationAttempts: 0,
        verificationSentAt: null,
      } }, { new: true }).select('+passwordHash');
      if (!promoted) throw conflict('Sign-in changed. Request a new email code.', 'SIGN_IN_CHANGED');
      await RefreshToken.updateMany({ user: user._id, revokedAt: null }, { $set: { revokedAt: new Date() } });
      user = promoted;
    }
    if (created && ref) await applyReferral(user, ref);
    const tokens = await startSession(req, res, String(user._id));
    res.json({ user: toMe(user), ...(isMobileClient(req) ? { tokens } : {}) });
  }),
);

authRouter.post(
  '/register',
  registerLimiter,
  accountAuthLimiter,
  antiBotGuard,
  validate(registerSchema),
  asyncHandler(async (req, res) => {
    const { email, password, name, ref } = req.body as ReturnType<typeof registerSchema.parse>;
    const existing = await User.findOne({ email });
    if (existing && (!env.emailEnabled || existing.emailVerified)) {
      throw conflict('An account with that email already exists', 'EMAIL_TAKEN');
    }

    const passwordHash = await argon2.hash(password, ARGON);
    if (env.emailEnabled) {
      const user =
        (existing ? await User.findOneAndUpdate(
          { _id: existing._id, emailVerified: false }, { $set: { name, passwordHash } }, { new: true },
        ) : null) ??
        new User({
          email,
          name,
          passwordHash,
          emailVerified: false,
          role: env.adminEmails.includes(email) ? 'admin' : 'user',
        });
      const isNew = user.isNew;
      if (existing && isNew) throw conflict('An account with that email already exists', 'EMAIL_TAKEN');
      if (isNew) await applyReferral(user, ref);
      await issueVerification(user);
      res.status(isNew ? 201 : 200).json({
        requiresVerification: true,
        email,
        message: `We sent a 6-digit code to ${email}. Enter it to activate your account.`,
      });
      return;
    }

    const user = await User.create({
      email,
      name,
      passwordHash,
      emailVerified: true,
      role: env.adminEmails.includes(email) ? 'admin' : 'user',
    });
    await applyReferral(user, ref);
    const tokens = await startSession(req, res, String(user._id));
    res.status(201).json({
      user: toMe(user, { hasPassword: true }),
      ...(isMobileClient(req) ? { tokens } : {}),
    });
  }),
);

authRouter.post(
  '/login',
  authLimiter,
  accountAuthLimiter,
  antiBotGuard,
  validate(loginSchema),
  asyncHandler(async (req, res) => {
    const { email, password } = req.body as ReturnType<typeof loginSchema.parse>;
    const user = await User.findOne({ email }).select('+passwordHash +verificationSentAt +verificationTokenExpiry');
    const ok = await argon2.verify(user?.passwordHash ?? (await getDummyHash()), password).catch(() => false);
    if (!user || !user.passwordHash || !ok) throw unauthorized('Email or password is incorrect', 'BAD_CREDENTIALS');

    if (env.emailEnabled && !user.emailVerified) {
      const stale =
        !user.verificationSentAt ||
        Date.now() - user.verificationSentAt.getTime() > 60_000 ||
        !user.verificationTokenExpiry ||
        user.verificationTokenExpiry < new Date();
      if (stale) await issueVerification(user);
      res.status(403).json({
        error: {
          code: 'EMAIL_UNVERIFIED',
          message: 'Your email is not verified yet. Enter the 6-digit code we sent you.',
        },
        requiresVerification: true,
        email: user.email,
      });
      return;
    }

    if (argon2.needsRehash(user.passwordHash, ARGON)) {
      const rehashed = await argon2.hash(password, ARGON);
      const result = await User.updateOne({
        _id: user._id, passwordHash: user.passwordHash,
      }, { $set: { passwordHash: rehashed } });
      if (!result.matchedCount) throw unauthorized('Email or password is incorrect', 'BAD_CREDENTIALS');
    }

    const tokens = await startSession(req, res, String(user._id));
    res.json({
      user: toMe(user),
      ...(isMobileClient(req) ? { tokens } : {}),
    });
  }),
);

authRouter.post(
  '/verify-email',
  authLimiter,
  validate(verifyEmailSchema),
  asyncHandler(async (req, res) => {
    const { email, code, token } = req.body as ReturnType<typeof verifyEmailSchema.parse>;
    let user: UserDoc | null = null;
    if (token) {
      user = await User.findOne({
        verificationToken: sha256(token),
        verificationTokenExpiry: { $gt: new Date() },
      }).select('+verificationToken +verificationCode +verificationTokenExpiry +verificationAttempts');
      if (!user) throw badRequest('Invalid or expired verification link. Please request a new code.', 'INVALID_VERIFICATION');
    } else if (email && code) {
      user = await User.findOne({ email }).select('+verificationToken +verificationCode +verificationTokenExpiry +verificationAttempts');
      if (!user || user.emailVerified || !user.verificationCode || !user.verificationTokenExpiry || user.verificationTokenExpiry < new Date()) {
        throw badRequest('Invalid or expired verification code. Please request a new one.', 'INVALID_VERIFICATION');
      }
      if (user.verificationAttempts >= 5) {
        res.status(429).json({ error: { code: 'TOO_MANY_CODES', message: 'Too many wrong codes. Please request a new code.' } });
        return;
      }
      if (!safeEqual(sha256(code), user.verificationCode)) {
        user.verificationAttempts += 1;
        await user.save();
        throw badRequest('Invalid verification code. Please try again.', 'INVALID_VERIFICATION');
      }
    } else {
      throw badRequest('Invalid verification request.', 'INVALID_VERIFICATION');
    }

    user.emailVerified = true;
    user.verificationToken = '';
    user.verificationCode = '';
    user.verificationTokenExpiry = null;
    user.verificationAttempts = 0;
    await user.save();
    const tokens = await startSession(req, res, String(user._id));
    res.json({
      user: toMe(user, { hasPassword: Boolean(user.passwordHash) }),
      ...(isMobileClient(req) ? { tokens } : {}),
    });
  }),
);

authRouter.post(
  '/resend-verification',
  registerLimiter,
  validate(resendVerificationSchema),
  asyncHandler(async (req, res) => {
    const { email } = req.body as ReturnType<typeof resendVerificationSchema.parse>;
    const generic = { ok: true, message: 'If this account needs verification, a new code is on its way.' };
    if (!env.emailEnabled) {
      res.json(generic);
      return;
    }
    const user = await User.findOne({ email }).select('+verificationSentAt');
    if (!user || user.emailVerified) {
      res.json(generic);
      return;
    }
    if (user.verificationSentAt && Date.now() - user.verificationSentAt.getTime() < 60_000) {
      res.json(generic);
      return;
    }
    await issueVerification(user);
    res.json(generic);
  }),
);

/**
 * Always answers the same way: a wrong address, a cooled-down address and a real send are
 * indistinguishable, so this endpoint can't be used to find out who has an account.
 */
authRouter.post(
  '/forgot-password',
  registerLimiter,
  accountAuthLimiter,
  antiBotGuard,
  validate(forgotPasswordSchema),
  asyncHandler(async (req, res) => {
    const { email } = req.body as ReturnType<typeof forgotPasswordSchema.parse>;
    const generic = {
      ok: true,
      message: `If that email has a Pairzee account, a reset link is on its way. It expires in ${RESET_TTL_MIN} minutes.`,
    };
    if (!env.emailEnabled) {
      res.json(generic);
      return;
    }
    const user = await User.findOne({ email }).select('+resetToken +resetTokenExpiry +resetSentAt');
    if (!user) {
      res.json(generic);
      return;
    }
    if (user.resetSentAt && Date.now() - user.resetSentAt.getTime() < RESET_COOLDOWN_MS) {
      res.json(generic);
      return;
    }
    await issuePasswordReset(user);
    res.json(generic);
  }),
);

/** Consumes the link once: the token is cleared, and every session opened with the old password is revoked. */
authRouter.post(
  '/reset-password',
  authLimiter,
  validate(resetPasswordSchema),
  asyncHandler(async (req, res) => {
    const { token, password } = req.body as ReturnType<typeof resetPasswordSchema.parse>;
    const user = await User.findOne({ resetToken: sha256(token), resetTokenExpiry: { $gt: new Date() } })
      .select('+resetToken +resetTokenExpiry +resetSentAt +passwordHash');
    if (!user) throw badRequest('This reset link is invalid or has expired. Request a new one.', 'INVALID_RESET');

    user.passwordHash = await argon2.hash(password, ARGON);
    user.resetToken = '';
    user.resetTokenExpiry = null;
    user.resetSentAt = null;
    // Holding the link proves control of the inbox, so the reset also settles any pending verification.
    user.emailVerified = true;
    await user.save();
    await RefreshToken.updateMany({ user: user._id, revokedAt: null }, { $set: { revokedAt: new Date() } });

    res.json({ ok: true, message: 'Password updated. Sign in with your new password.' });
  }),
);

/** The client id is public by design; this lets the web app show Google sign-in without a build-time env var. */
authRouter.get(
  '/google/config',
  asyncHandler(async (_req, res) => {
    res.json({ clientId: env.GOOGLE_CLIENT_ID || null });
  }),
);

authRouter.post(
  '/google',
  authLimiter,
  validate(googleSchema),
  asyncHandler(async (req, res) => {
    const { credential, code, redirect_uri, ref } = req.body as ReturnType<typeof googleSchema.parse>;
    const identity = await googleIdentity({ credential, code, redirect_uri });

    const email = identity.email;
    let user = await User.findOne({ $or: [{ googleId: identity.sub }, { email }] }).select('+passwordHash');
    let created = false;
    if (!user) {
      user = await User.create({
        email,
        googleId: identity.sub,
        name: (identity.name ?? email.split('@')[0] ?? 'Friend').slice(0, 40),
        role: env.adminEmails.includes(email) ? 'admin' : 'user',
      });
      created = true;
    } else if (!user.googleId) {
      user.googleId = identity.sub;
      await user.save();
    }
    if (created) await applyReferral(user, ref);

    const tokens = await startSession(req, res, String(user._id));
    res.status(created ? 201 : 200).json({
      user: toMe(user),
      ...(isMobileClient(req) ? { tokens } : {}),
    });
  }),
);

/** Rotates the refresh token. Reuse of a revoked token revokes the whole family. */
authRouter.post(
  '/refresh',
  asyncHandler(async (req, res) => {
    const token = extractRefreshToken(req);
    if (!token) throw unauthorized('No session', 'NO_REFRESH');

    const row = await RefreshToken.findOne({ tokenHash: sha256(token) });
    if (!row) {
      clearSessionCookies(res);
      throw unauthorized('Session ended', 'NO_REFRESH');
    }
    if (row.revokedAt || row.expiresAt.getTime() < Date.now()) {
      if (row.revokedAt) {
        // Allow a short grace window for concurrent tabs/requests racing on the same refresh token.
        if (Date.now() - row.revokedAt.getTime() < 15_000 && row.expiresAt.getTime() >= Date.now()) {
          const exists = await User.exists({ _id: row.user });
          if (exists) {
            const accessToken = setAccessCookie(res, String(row.user));
            res.json({
              ok: true,
              ...(isMobileClient(req) ? { tokens: { accessToken, refreshToken: token } } : {}),
            });
            return;
          }
        }
        await RefreshToken.updateMany({ user: row.user, revokedAt: null }, { $set: { revokedAt: new Date() } });
      }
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
    const tokens = await startSession(req, res, String(row.user));
    res.json({
      ok: true,
      ...(isMobileClient(req) ? { tokens } : {}),
    });
  }),
);

authRouter.post(
  '/logout',
  asyncHandler(async (req, res) => {
    const token = extractRefreshToken(req);
    if (token) {
      const rt = await RefreshToken.findOneAndUpdate({ tokenHash: sha256(token) }, { $set: { revokedAt: new Date() } })
        .select('user')
        .lean();
      if (rt?.user) {
        await User.updateOne({ _id: rt.user }, { $set: { isOnline: false, lastActiveAt: new Date(0) } });
      }
    }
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
  requireProfilePhoto,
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
