import { Router } from 'express';
import { z } from 'zod';
import {
  moodSchema,
  profileUpdateSchema,
  settingsSchema,
  verificationSubmitSchema,
  type MoodId,
  type ProfileUpdateInput,
} from '@f2s/shared';
import { destroyAssets } from '../config/cloudinary';
import { env } from '../config/env';
import { asyncHandler, badRequest, conflict } from '../lib/errors';
import { toMe } from '../lib/serialize';
import { ownsPublicId, verifyImageUpload } from '../lib/uploads';
import { requireAuth } from '../middleware/auth';
import { validate } from '../middleware/validate';
import { User } from '../models/User';
import { emitToPair } from '../realtime/bus';

export const profileRouter = Router();
profileRouter.use(requireAuth);

const activitySchema = z.object({
  page: z.enum(['/', '/onboarding', '/discover', '/pair', '/profile', '/admin', '/safety', '/privacy', '/terms']),
});

profileRouter.post(
  '/activity',
  validate(activitySchema),
  asyncHandler(async (req, res) => {
    const { page } = req.body as z.infer<typeof activitySchema>;
    const now = new Date();
    const newOpen = { $lt: [{ $ifNull: ['$activity.lastSeenAt', new Date(0)] }, new Date(now.getTime() - 30 * 60_000)] };
    const firstOpen = { $ifNull: ['$activity.firstOpenAt', now] };
    const day = { $dateDiff: { startDate: firstOpen, endDate: now, unit: 'day', timezone: 'UTC' } };
    const recent = { $ifNull: ['$activity.recentOpens', []] };

    // One atomic update counts a return after 30 minutes without activity as a new open.
    await User.updateOne({ _id: req.user!._id }, [{
      $set: {
        'activity.firstOpenAt': firstOpen,
        'activity.lastSeenAt': now,
        'activity.lastPage': page,
        'activity.opens': { $add: [{ $ifNull: ['$activity.opens', 0] }, { $cond: [newOpen, 1, 0] }] },
        'activity.recentOpens': { $cond: [newOpen, { $slice: [{ $concatArrays: [[now], recent] }, 10] }, recent] },
        'activity.returnedDay1': { $or: [{ $ifNull: ['$activity.returnedDay1', false] }, { $eq: [day, 1] }] },
        'activity.returnedDay7': { $or: [{ $ifNull: ['$activity.returnedDay7', false] }, { $eq: [day, 7] }] },
      },
    }], { timestamps: false });
    res.json({ ok: true });
  }),
);

/** Create or update the full profile. A valid submission marks the account as onboarded. */
profileRouter.put(
  '/',
  validate(profileUpdateSchema),
  asyncHandler(async (req, res) => {
    const user = req.user!;
    const input = req.body as ProfileUpdateInput;
    const folder = `f2s/profiles/${user._id}`;

    const ids = input.photos.map((p) => p.publicId);
    if (new Set(ids).size !== ids.length) throw badRequest('Duplicate photos', 'BAD_PHOTO');
    if (!ids.every((id) => ownsPublicId(id, folder))) throw badRequest('Invalid photo', 'BAD_PHOTO');

    const known = new Map(user.photos.map((p) => [p.publicId, { publicId: p.publicId, width: p.width, height: p.height }]));
    const added = await Promise.all(ids.filter((id) => !known.has(id)).map(verifyImageUpload));
    for (const p of added) known.set(p.publicId, p);
    const photos = ids.map((id) => known.get(id)!);
    const removed = user.photos.map((p) => p.publicId).filter((id) => !ids.includes(id));

    user.set({
      name: input.name,
      dob: new Date(`${input.dob}T00:00:00.000Z`),
      gender: input.gender,
      lookingFor: [...new Set(input.lookingFor)],
      interests: [...new Set(input.interests)],
      bio: input.bio,
      city: input.city,
      photos,
      onboarded: true,
    });
    if (input.discoverable !== undefined) user.discoverable = input.discoverable;
    if (input.location) user.location = { type: 'Point', coordinates: [input.location.lng, input.location.lat] };
    else if (input.location === null) user.set('location', undefined);

    await user.save();
    void destroyAssets(removed);
    res.json({ user: toMe(user) });
  }),
);

profileRouter.patch(
  '/mood',
  validate(moodSchema),
  asyncHandler(async (req, res) => {
    const { mood } = req.body as { mood: MoodId | null };
    req.user!.set('mood', mood);
    await req.user!.save();
    if (req.user!.pairId) {
      emitToPair(String(req.user!.pairId), 'partner:mood', { userId: String(req.user!._id), mood });
    }
    res.json({ user: toMe(req.user!) });
  }),
);

profileRouter.patch(
  '/settings',
  validate(settingsSchema),
  asyncHandler(async (req, res) => {
    const { dnd } = req.body as { dnd?: boolean };
    if (dnd !== undefined) req.user!.settings.dnd = dnd;
    await req.user!.save();
    res.json({ user: toMe(req.user!) });
  }),
);

profileRouter.get(
  '/invite',
  asyncHandler(async (req, res) => {
    const user = req.user!;
    const joined = await User.countDocuments({ referredBy: user._id });
    res.json({
      code: user.inviteCode,
      url: `${env.primaryClientUrl}/signup?ref=${user.inviteCode}`,
      joined,
    });
  }),
);

/** Selfie check: the person submits a private selfie, a moderator approves it from the admin queue. */
profileRouter.post(
  '/verification',
  validate(verificationSubmitSchema),
  asyncHandler(async (req, res) => {
    const user = req.user!;
    const { publicId } = req.body as { publicId: string };
    if (!ownsPublicId(publicId, `f2s/selfies/${user._id}`)) throw badRequest('Invalid selfie', 'BAD_PHOTO');
    if (user.verification.status === 'verified') throw conflict('You are already verified', 'ALREADY_VERIFIED');

    user.verification.status = 'pending';
    user.verification.selfiePublicId = publicId;
    user.verification.submittedAt = new Date();
    await user.save();
    res.json({ user: toMe(user) });
  }),
);
