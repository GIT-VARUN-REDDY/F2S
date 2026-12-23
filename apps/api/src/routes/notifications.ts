import { Router } from 'express';
import { z } from 'zod';
import { idSchema, type NotificationList } from '@f2s/shared';
import { env } from '../config/env';
import { asyncHandler } from '../lib/errors';
import { contentCutoff, CONTENT_RETENTION_SECONDS } from '../lib/content-retention';
import { toNotification } from '../lib/serialize';
import { visibleFreeTogetherMatch } from '../lib/free-together-storage';
import { requireAuth } from '../middleware/auth';
import { validate } from '../middleware/validate';
import { Notification } from '../models/Content';
import { User } from '../models/User';

export const notificationsRouter = Router();
notificationsRouter.use(requireAuth);

const listQuery = z.object({ limit: z.coerce.number().int().min(1).max(60).default(30) });
const readBody = z.object({ ids: z.array(idSchema).max(100).optional() });
const retained = () => env.CHAT_NOTIFICATION_RETENTION_24H ? { createdAt: { $gt: contentCutoff() } } : {};

notificationsRouter.get(
  '/',
  validate(listQuery, 'query'),
  asyncHandler(async (req, res) => {
    const me = req.user!._id;
    const { limit } = req.query as unknown as z.infer<typeof listQuery>;

    // Keep previously saved records, but don't present retired Hangout notices.
    const match = env.PAIRZEE_FREE_TOGETHER_PREVIEW
      ? await visibleFreeTogetherMatch(me, req.user!.pairId) : null;
    const visible = {
      user: me, 'data.event': { $ne: 'pair_hangout' }, ...retained(),
      $or: [
        { type: { $ne: 'free_together' } },
        ...(match ? [{ type: 'free_together', 'data.pairId': match.pairId,
          'data.matchId': match.matchId, retentionExpiresAt: { $gt: new Date() } }] : []),
      ],
    };
    const [rows, unread] = await Promise.all([
      Notification.find(visible).sort({ createdAt: -1 }).limit(limit).lean(),
      Notification.countDocuments({ ...visible, readAt: null }),
    ]);
    const actorIds = [...new Set(rows.flatMap((r) => (r.actor ? [String(r.actor)] : [])))];
    const actors = actorIds.length
      ? await User.find({ _id: { $in: actorIds } }).select('name photos verification').lean()
      : [];
    const byId = new Map(actors.map((a) => [String(a._id), a]));

    const body: NotificationList = {
      items: rows.map((n) => toNotification(n, n.actor ? (byId.get(String(n.actor)) ?? null) : null)),
      unread,
      ...(env.CHAT_NOTIFICATION_RETENTION_24H ? { retentionSeconds: CONTENT_RETENTION_SECONDS } : {}),
    };
    res.json(body);
  }),
);

/** Mark specific notifications read, or everything when no ids are given. */
notificationsRouter.post(
  '/read',
  validate(readBody),
  asyncHandler(async (req, res) => {
    const { ids } = req.body as z.infer<typeof readBody>;
    await Notification.updateMany(
      { user: req.user!._id, readAt: null, ...retained(), ...(ids?.length ? { _id: { $in: ids } } : {}) },
      { $set: { readAt: new Date() } },
    );
    res.json({ ok: true });
  }),
);

notificationsRouter.delete(
  '/',
  asyncHandler(async (req, res) => {
    await Notification.deleteMany({ user: req.user!._id, type: { $ne: 'pair_request' } });
    res.json({ ok: true });
  }),
);

/** Clear only this account's inbox, including alerts for pending pair requests.
 * Pending requests themselves stay in PairRequest and remain actionable. The
 * older clear endpoint above is left intact for clients without that screen.
 */
notificationsRouter.delete(
  '/all',
  asyncHandler(async (req, res) => {
    await Notification.deleteMany({ user: req.user!._id });
    res.json({ ok: true });
  }),
);
