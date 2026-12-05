import { Router } from 'express';
import { z } from 'zod';
import { fcmTokenSchema, pushSubscriptionSchema } from '@f2s/shared';
import { env } from '../config/env';
import { asyncHandler } from '../lib/errors';
import { requireAuth } from '../middleware/auth';
import { pushLimiter } from '../middleware/rateLimit';
import { validate } from '../middleware/validate';
import { claimFcmDevice, removeFcmDevice } from '../models/FcmDevice';
import { User } from '../models/User';

export const pushRouter = Router();

const MAX_SUBSCRIPTIONS = 5;
const fcmRegistration = fcmTokenSchema.extend({ nativeCallUi: z.union([z.literal(1), z.literal(2)]).optional() });

pushRouter.get('/key', (_req, res) => {
  res.json({
    publicKey: env.pushEnabled ? env.VAPID_PUBLIC_KEY : null,
    fcmEnabled: env.fcmEnabled,
    offlineChatEnabled: Boolean(env.CHAT_OFFLINE_DELIVERY),
    ...(env.PAIRZEE_QA_FIREBASE_PROJECT ? {
      nativeCallQa: { transport: 2, firebaseProject: env.PAIRZEE_QA_FIREBASE_PROJECT },
    } : {}),
  });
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
  validate(fcmRegistration),
  asyncHandler(async (req, res) => {
    const { token, platform, nativeCallUi } = req.body as z.infer<typeof fcmRegistration>;
    const me = req.user!._id;
    await claimFcmDevice(me, token, platform, nativeCallUi);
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
    await removeFcmDevice(req.user!._id, token);
    res.json({ ok: true });
  }),
);
