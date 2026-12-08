import { Router } from 'express';
import { z } from 'zod';
import { ageFromDob, idSchema, pairRequestSchema, type PairRequestDTO } from '@f2s/shared';
import { asyncHandler, badRequest, conflict, forbidden, notFound } from '../lib/errors';
import { isBlockedBetween } from '../lib/discover';
import { acceptHangout, getHangout, hangoutAcceptance, hangoutParams, hangoutProposal, proposeHangout } from '../lib/hangout';
import { notify } from '../lib/notify';
import { acceptRequest, endPair, serializePair } from '../lib/pairing';
import { toLite } from '../lib/serialize';
import { requireAuth, requireOnboarded } from '../middleware/auth';
import { antiBotGuard } from '../middleware/antiBot';
import { pairRequestLimiter } from '../middleware/rateLimit';
import { validate } from '../middleware/validate';
import { Notification } from '../models/Content';
import { Pair, PairRequest, type IPairRequest } from '../models/Pair';
import { User } from '../models/User';

export const pairsRouter = Router();
pairsRouter.use(requireAuth);

const hangoutPath = '/:pairId/hangout';
function currentHangoutPair(userPair: unknown, pairId: string) {
  if (String(userPair) !== pairId) throw notFound('This Pair Space is no longer available.');
  return pairId;
}

pairsRouter.get(
  hangoutPath,
  validate(hangoutParams, 'params'),
  asyncHandler(async (req, res) => {
    const user = req.user!;
    const pairId = currentHangoutPair(user.pairId, String(req.params.pairId));
    res.json({ hangout: await getHangout(pairId, String(user._id)) });
  }),
);

pairsRouter.put(
  hangoutPath,
  requireOnboarded,
  pairRequestLimiter,
  validate(hangoutParams, 'params'),
  validate(hangoutProposal),
  asyncHandler(async (req, res) => {
    const user = req.user!;
    const pairId = currentHangoutPair(user.pairId, String(req.params.pairId));
    res.json({ hangout: await proposeHangout(pairId, String(user._id), req.body as z.infer<typeof hangoutProposal>) });
  }),
);

pairsRouter.post(
  hangoutPath + '/accept',
  requireOnboarded,
  pairRequestLimiter,
  validate(hangoutParams, 'params'),
  validate(hangoutAcceptance),
  asyncHandler(async (req, res) => {
    const user = req.user!;
    const pairId = currentHangoutPair(user.pairId, String(req.params.pairId));
    const { id } = req.body as z.infer<typeof hangoutAcceptance>;
    res.json({ hangout: await acceptHangout(pairId, String(user._id), id) });
  }),
);

const MAX_PENDING_OUTGOING = 20;
const idParams = z.object({ id: idSchema });
const unexpiredGrowthRequest = () => ({ $or: [{ growthInvite: { $ne: true } }, { expiresAt: { $gt: new Date() } }] });

async function toRequestDTOs(rows: IPairRequest[], viewerId: string): Promise<PairRequestDTO[]> {
  if (rows.length === 0) return [];
  const otherIds = rows.map((r) => (String(r.from) === viewerId ? r.to : r.from));
  const users = await User.find({ _id: { $in: otherIds } })
    .select('name dob city photos verification')
    .lean();
  const byId = new Map(users.map((u) => [String(u._id), u]));

  return rows.flatMap((r) => {
    const incoming = String(r.to) === viewerId;
    const other = byId.get(String(incoming ? r.from : r.to));
    if (!other) return [];
    return [
      {
        id: String(r._id),
        direction: incoming ? ('incoming' as const) : ('outgoing' as const),
        user: { ...toLite(other), age: other.dob ? ageFromDob(other.dob) : null, city: other.city ?? '' },
        message: r.message ?? '',
        createdAt: new Date(r.createdAt).toISOString(),
      },
    ];
  });
}

pairsRouter.get(
  '/current',
  asyncHandler(async (req, res) => {
    const user = req.user!;
    const pair = user.pairId ? await Pair.findOne({ _id: user.pairId, status: 'active' }).lean() : null;
    res.json({ pair: pair ? await serializePair(pair, String(user._id)) : null });
  }),
);

pairsRouter.delete(
  '/current',
  asyncHandler(async (req, res) => {
    const user = req.user!;
    if (!user.pairId) throw notFound('You are not paired');
    await endPair(user.pairId, String(user._id));
    res.json({ ok: true });
  }),
);

pairsRouter.get(
  '/requests',
  asyncHandler(async (req, res) => {
    const me = req.user!._id;
    const rows = await PairRequest.find({ status: 'pending', $and: [
      { $or: [{ from: me }, { to: me }] }, unexpiredGrowthRequest(),
    ] })
      .sort({ createdAt: -1 })
      .limit(60)
      .lean();
    res.json({ items: await toRequestDTOs(rows, String(me)) });
  }),
);

/** Send a pair request. If they already requested you, this accepts theirs and pairs you instantly. */
pairsRouter.post(
  '/requests',
  requireOnboarded,
  pairRequestLimiter,
  antiBotGuard,
  validate(pairRequestSchema),
  asyncHandler(async (req, res) => {
    const user = req.user!;
    const me = String(user._id);
    const { to, message } = req.body as z.infer<typeof pairRequestSchema>;

    if (to === me) throw badRequest("You can't pair with yourself");
    if (user.pairId) throw conflict('You already have a pair. Unpair first to meet someone new.', 'ALREADY_PAIRED');

    const [target, blocked] = await Promise.all([
      User.findOne({ _id: to, onboarded: true, discoverable: true }).select('_id pairId').lean(),
      isBlockedBetween(user._id, to),
    ]);
    if (!target || blocked) throw notFound('That profile is not available');
    if (target.pairId) throw conflict('They just paired with someone else', 'TARGET_PAIRED');

    const reverse = await PairRequest.findOne({ from: to, to: me, status: 'pending', ...unexpiredGrowthRequest() }).select('_id').lean();
    if (reverse) {
      const pair = await acceptRequest(String(reverse._id), me);
      await Notification.updateMany(
        { user: me, type: 'pair_request', 'data.requestId': String(reverse._id) },
        { $set: { readAt: new Date() } },
      );
      return res.status(201).json({ paired: true, pair: await serializePair(pair.toObject(), me) });
    }

    const outgoing = await PairRequest.countDocuments({ from: me, status: 'pending' });
    if (outgoing >= MAX_PENDING_OUTGOING) {
      throw forbidden('You have a lot of open requests. Wait for replies or cancel a few.', 'TOO_MANY_REQUESTS');
    }

    const created = await PairRequest.create({ from: me, to, message: message ?? '' }).catch((err: { code?: number }) => {
      if (err.code === 11000) throw conflict('You already sent them a request', 'ALREADY_REQUESTED');
      throw err;
    });

    await notify(to, 'pair_request', {
      actorId: me,
      data: { requestId: String(created._id), message: message ?? '' },
      push: {
        title: `${user.name} wants to pair with you`,
        body: message || 'Open Pairzee to accept or decline.',
        url: '/discover',
        tag: 'pair-request',
        channelId: 'pair_requests',
        data: { type: 'pair_request', requestId: String(created._id), actorId: me },
      },
    });
    res.status(201).json({ paired: false, requestId: String(created._id) });
  }),
);

pairsRouter.post(
  '/requests/:id/accept',
  validate(idParams, 'params'),
  asyncHandler(async (req, res) => {
    const user = req.user!;
    if (user.pairId) throw conflict('You already have a pair', 'ALREADY_PAIRED');
    const { id } = req.params as z.infer<typeof idParams>;
    const pair = await acceptRequest(id, String(user._id));
    await Notification.updateMany(
      { user: user._id, type: 'pair_request', 'data.requestId': id },
      { $set: { readAt: new Date() } },
    );
    res.json({ pair: await serializePair(pair.toObject(), String(user._id)) });
  }),
);

pairsRouter.post(
  '/requests/:id/decline',
  validate(idParams, 'params'),
  asyncHandler(async (req, res) => {
    const me = req.user!._id;
    const { id } = req.params as z.infer<typeof idParams>;
    const r = await PairRequest.updateOne(
      { _id: id, to: me, status: 'pending' },
      { $set: { status: 'declined', respondedAt: new Date() } },
    );
    if (r.modifiedCount === 0) throw notFound('That request is no longer available', 'REQUEST_GONE');
    await Notification.deleteMany({ user: me, type: 'pair_request', 'data.requestId': id });
    res.json({ ok: true });
  }),
);

/** Withdraw a request you sent. */
pairsRouter.delete(
  '/requests/:id',
  validate(idParams, 'params'),
  asyncHandler(async (req, res) => {
    const me = req.user!._id;
    const { id } = req.params as z.infer<typeof idParams>;
    const r = await PairRequest.findOneAndUpdate(
      { _id: id, from: me, status: 'pending' },
      { $set: { status: 'cancelled', respondedAt: new Date() } },
    );
    if (!r) throw notFound('That request is no longer available', 'REQUEST_GONE');
    await Notification.deleteMany({ user: r.to, type: 'pair_request', 'data.requestId': id });
    res.json({ ok: true });
  }),
);
