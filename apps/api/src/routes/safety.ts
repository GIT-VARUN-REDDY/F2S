import { Router } from 'express';
import { z } from 'zod';
import { blockSchema, idSchema, reportSchema } from '@f2s/shared';
import { asyncHandler, badRequest, notFound } from '../lib/errors';
import { endPair } from '../lib/pairing';
import { toLite } from '../lib/serialize';
import { requireAuth } from '../middleware/auth';
import { reportLimiter } from '../middleware/rateLimit';
import { validate } from '../middleware/validate';
import { Pair, PairRequest } from '../models/Pair';
import { Block, Report, Swipe } from '../models/Social';
import { User } from '../models/User';

export const safetyRouter = Router();
safetyRouter.use(requireAuth);

/** Distinct reporters before a profile is hidden from discovery pending review. */
const AUTO_HIDE_AT = 5;
const AUTO_HIDE_UNDERAGE_AT = 2;

safetyRouter.post(
  '/report',
  reportLimiter,
  validate(reportSchema),
  asyncHandler(async (req, res) => {
    const me = req.user!._id;
    const { userId, reason, details } = req.body as z.infer<typeof reportSchema>;
    if (userId === String(me)) throw badRequest("You can't report yourself");
    if (!(await User.exists({ _id: userId }))) throw notFound('Profile not found');

    await Report.create({ reporter: me, target: userId, reason, details: details ?? '' });

    const open = await Report.find({ target: userId, status: 'open' }).select('reporter reason').lean();
    const reporters = new Set(open.map((r) => String(r.reporter)));
    const underage = new Set(open.filter((r) => r.reason === 'underage').map((r) => String(r.reporter)));
    if (reporters.size >= AUTO_HIDE_AT || underage.size >= AUTO_HIDE_UNDERAGE_AT) {
      await User.updateOne({ _id: userId }, { $set: { discoverable: false } });
    }
    res.json({ ok: true });
  }),
);

safetyRouter.get(
  '/blocks',
  asyncHandler(async (req, res) => {
    const rows = await Block.find({ blocker: req.user!._id }).sort({ createdAt: -1 }).limit(200).lean();
    const users = await User.find({ _id: { $in: rows.map((r) => r.blocked) } })
      .select('name photos verification')
      .lean();
    res.json({ items: users.map(toLite) });
  }),
);

/** Blocking also ends any shared pair, cancels requests either way, and hides both people from each other. */
safetyRouter.post(
  '/block',
  validate(blockSchema),
  asyncHandler(async (req, res) => {
    const user = req.user!;
    const me = user._id;
    const { userId } = req.body as z.infer<typeof blockSchema>;
    if (userId === String(me)) throw badRequest("You can't block yourself");
    if (!(await User.exists({ _id: userId }))) throw notFound('Profile not found');

    await Block.updateOne({ blocker: me, blocked: userId }, { $setOnInsert: { blocker: me, blocked: userId } }, { upsert: true });

    const current = await User.findById(me).select('pairId').lean();
    if (current?.pairId) {
      const pair = await Pair.findById(current.pairId).select('members').lean();
      if (pair?.members.some((m) => String(m) === userId)) await endPair(current.pairId, String(me));
    }
    await Promise.all([
      PairRequest.updateMany(
        { status: 'pending', $or: [{ from: me, to: userId }, { from: userId, to: me }] },
        { $set: { status: 'cancelled', respondedAt: new Date() } },
      ),
      Swipe.deleteMany({ $or: [{ from: me, to: userId }, { from: userId, to: me }] }),
    ]);
    res.json({ ok: true });
  }),
);

const unblockParams = z.object({ userId: idSchema });
safetyRouter.delete(
  '/block/:userId',
  validate(unblockParams, 'params'),
  asyncHandler(async (req, res) => {
    const { userId } = req.params as z.infer<typeof unblockParams>;
    await Block.deleteOne({ blocker: req.user!._id, blocked: userId });
    res.json({ ok: true });
  }),
);
