import { eligibleProfilePhotoFilter } from '../lib/profile-face-policy';
import { Router } from 'express';
import { Types } from 'mongoose';
import { z } from 'zod';
import { env } from '../config/env';
import { logger } from '../config/logger';
import { asyncHandler, conflict, forbidden, notFound } from '../lib/errors';
import {
  activeGrowthPair, aggregateGrowthMetrics, growthCodeDigest, growthState, GROWTH_INVITE_PATTERN,
  issueGrowthInvite, submitGrowthAnswer,
} from '../lib/growth';
import { notify } from '../lib/notify';
import { requireAdmin, requireAuth, requireOnboarded } from '../middleware/auth';
import { adminLimiter, growthInviteIssueLimiter, growthInviteRedeemLimiter } from '../middleware/rateLimit';
import { validate } from '../middleware/validate';
import { GrowthInvite } from '../models/Growth';
import { PairRequest } from '../models/Pair';
import { Block } from '../models/Social';
import { User } from '../models/User';

export const growthRouter = Router();
const answerSchema = z.object({ id: z.string().regex(/^\d{4}-\d{2}-\d{2}$/), choice: z.number().int().min(0).max(1), guess: z.number().int().min(0).max(1) }).strict();
const redeemSchema = z.object({ code: z.string().trim().toUpperCase().regex(GROWTH_INVITE_PATTERN) }).strict();
const consentMessage = 'I entered your private Pairzee invite code.';
const unavailable = () => notFound('That invite is not available. Ask for a new code.', 'GROWTH_INVITE_GONE');

growthRouter.use((_req, res, next) => {
  res.set('Cache-Control', 'private, no-store');
  next();
}, requireAuth);
growthRouter.get('/', asyncHandler(async (req, res) => {
  if (!env.GROWTH_PILOT_ENABLED) return res.json({ enabled: false });
  const user = req.user!;
  const pair = user.pairId ? await activeGrowthPair(user.pairId, user._id) : null;
  res.json(await growthState(new Date(), user._id, pair));
}));
growthRouter.use((_req, _res, next) => next(env.GROWTH_PILOT_ENABLED ? undefined : notFound()));

growthRouter.post('/answer', requireOnboarded, validate(answerSchema), asyncHandler(async (req, res) => {
  const user = req.user!;
  const pair = user.pairId ? await activeGrowthPair(user.pairId, user._id) : null;
  if (!pair) throw forbidden('You need a pair for this', 'NOT_PAIRED');
  res.json(await submitGrowthAnswer(new Date(), user._id, pair, req.body as z.infer<typeof answerSchema>));
}));

growthRouter.post('/invites', requireOnboarded, growthInviteIssueLimiter, asyncHandler(async (req, res) => {
  const user = req.user!;
  if (user.pairId) throw conflict('You already have a pair', 'ALREADY_PAIRED');
  if (!user.discoverable || !user.emailVerified) throw forbidden('Your account cannot create invites right now');
  const code = await issueGrowthInvite(user._id, new Date());
  res.status(201).json({ code });
}));
growthRouter.delete('/invites', asyncHandler(async (req, res) => {
  await GrowthInvite.updateMany({ owner: req.user!._id, active: true }, { $set: { active: false } });
  res.json({ ok: true });
}));

growthRouter.post('/invites/redeem', requireOnboarded, growthInviteRedeemLimiter, validate(redeemSchema), asyncHandler(async (req, res) => {
  const user = req.user!;
  if (user.pairId) throw conflict('You already have a pair', 'ALREADY_PAIRED');
  if (!user.discoverable || !user.emailVerified) throw forbidden('Your account cannot redeem invites right now');
  const { code } = req.body as z.infer<typeof redeemSchema>;
  const now = new Date();
  const filter = { digest: growthCodeDigest(code), active: true, expiresAt: { $gt: now } };
  const invite = await GrowthInvite.findOne(filter).select('_id owner').lean();
  if (!invite || invite.owner.equals(user._id)) throw unavailable();
  const from = user._id;
  const to = invite.owner;
  const [owner, blocked, requestCount] = await Promise.all([
    User.exists({ _id: to, onboarded: true, emailVerified: true, discoverable: true, pairId: null, ...eligibleProfilePhotoFilter() }),
    Block.exists({ $or: [{ blocker: from, blocked: to }, { blocker: to, blocked: from }] }),
    PairRequest.countDocuments({ from, status: 'pending' }),
  ]);
  if (!owner || blocked) throw unavailable();
  if (requestCount >= 20) throw forbidden('Cancel an open request or wait for a reply first.', 'TOO_MANY_REQUESTS');
  if (await PairRequest.exists({ from, to, status: 'pending' })) {
    throw conflict('You already sent this person a request.', 'ALREADY_REQUESTED');
  }
  const id = new Types.ObjectId();
  // Reserve this exact code atomically. Any member of the pair will still need to
  // explicitly accept a real request, so possession of a leaked code cannot create a pair.
  const claimed = await GrowthInvite.updateOne({ ...filter, _id: invite._id }, {
    $set: { active: false, request: id },
  });
  if (claimed.modifiedCount !== 1) throw unavailable();
  try {
    await PairRequest.create({
      _id: id, from, to, message: consentMessage, growthInvite: true,
      expiresAt: new Date(now.getTime() + 24 * 60 * 60_000),
    });
  } catch (err) {
    if (typeof err === 'object' && err !== null && 'code' in err && err.code === 11000) {
      throw conflict('You already sent this person a request.', 'ALREADY_REQUESTED');
    }
    throw err;
  }
  if (await Block.exists({ $or: [{ blocker: from, blocked: to }, { blocker: to, blocked: from }] })) {
    await PairRequest.updateOne({ _id: id, status: 'pending' }, { $set: { status: 'cancelled', respondedAt: new Date() } });
    throw unavailable();
  }
  try {
    await GrowthInvite.updateOne({ _id: invite._id }, { $set: { redeemedAt: now } });
  } catch {
    logger.warn('Pairzee growth invite telemetry write failed');
  }
  // Visible in the usual requests inbox. No experimental offline push while push verification is on hold.
  await notify(to, 'pair_request', { actorId: from, data: { requestId: String(id), message: consentMessage } });
  res.status(201).json({ ok: true, requestId: String(id) });
}));

growthRouter.get('/metrics', requireAdmin, adminLimiter, asyncHandler(async (_req, res) => {
  res.json(await aggregateGrowthMetrics(new Date()));
}));
