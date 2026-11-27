import { Router } from 'express';
import { z } from 'zod';
import { pushSubscriptionSchema } from '@twyne/shared';
import { env } from '../config/env';
import { asyncHandler } from '../lib/errors';
import { requireAuth } from '../middleware/auth';
import { validate } from '../middleware/validate';
import { User } from '../models/User';

export const pushRouter = Router();

const MAX_SUBSCRIPTIONS = 5;

pushRouter.get('/key', (_req, res) => {
  res.json({ publicKey: env.pushEnabled ? env.VAPID_PUBLIC_KEY : null });
});

pushRouter.post(
  '/subscribe',
  requireAuth,
  validate(pushSubscriptionSchema),
  asyncHandler(async (req, res) => {
    const sub = req.body as z.infer<typeof pushSubscriptionSchema>;
    const me = req.user!._id;
    // Replace any existing entry for this endpoint, then cap the list (newest wins).
    await User.updateOne({ _id: me }, { $pull: { pushSubscriptions: { endpoint: sub.endpoint } } });
    await User.updateOne(
      { _id: me },
      { $push: { pushSubscriptions: { $each: [sub], $slice: -MAX_SUBSCRIPTIONS } } },
    );
    res.json({ ok: true });
  }),
);

const unsubscribeBody = z.object({ endpoint: z.string().url().max(1000) });
pushRouter.post(
  '/unsubscribe',
  requireAuth,
  validate(unsubscribeBody),
  asyncHandler(async (req, res) => {
    const { endpoint } = req.body as z.infer<typeof unsubscribeBody>;
    await User.updateOne({ _id: req.user!._id }, { $pull: { pushSubscriptions: { endpoint } } });
    res.json({ ok: true });
  }),
);
