import { Router } from 'express';
import { z } from 'zod';
import { fcmTokenSchema, pushSubscriptionSchema } from '@f2s/shared';
import { env } from '../config/env';
import { asyncHandler } from '../lib/errors';
import { requireAuth } from '../middleware/auth';
import { pushLimiter } from '../middleware/rateLimit';
import { validate } from '../middleware/validate';
import { User } from '../models/User';

export const pushRouter = Router();

const MAX_SUBSCRIPTIONS = 5;

pushRouter.get('/key', (_req, res) => {
  res.json({ publicKey: env.pushEnabled ? env.VAPID_PUBLIC_KEY : null, fcmEnabled: env.fcmEnabled });
});

pushRouter.post(
  '/subscribe',
  requireAuth,
  pushLimiter,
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
  pushLimiter,
  validate(unsubscribeBody),
  asyncHandler(async (req, res) => {
    const { endpoint } = req.body as z.infer<typeof unsubscribeBody>;
    await User.updateOne({ _id: req.user!._id }, { $pull: { pushSubscriptions: { endpoint } } });
    res.json({ ok: true });
  }),
);

pushRouter.post(
  '/fcm',
  requireAuth,
  pushLimiter,
  validate(fcmTokenSchema),
  asyncHandler(async (req, res) => {
    const { token, platform } = req.body as z.infer<typeof fcmTokenSchema>;
    const me = req.user!._id;
    await User.updateOne({ _id: me }, { $pull: { fcmTokens: { token } } });
    await User.updateOne(
      { _id: me },
      { $push: { fcmTokens: { $each: [{ token, platform, updatedAt: new Date() }], $slice: -MAX_SUBSCRIPTIONS } } },
    );
    res.json({ ok: true });
  }),
);

const fcmRemoveBody = z.object({ token: z.string().min(20).max(4096) });
pushRouter.post(
  '/fcm/unregister',
  requireAuth,
  pushLimiter,
  validate(fcmRemoveBody),
  asyncHandler(async (req, res) => {
    const { token } = req.body as z.infer<typeof fcmRemoveBody>;
    await User.updateOne({ _id: req.user!._id }, { $pull: { fcmTokens: { token } } });
    res.json({ ok: true });
  }),
);
