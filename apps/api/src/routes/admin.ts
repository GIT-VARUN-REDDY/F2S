import { Router } from 'express';
import { z } from 'zod';
import { idSchema } from '@f2s/shared';
import { destroyAssets, signedPrivateUrl } from '../config/cloudinary';
import { logger } from '../config/logger';
import { asyncHandler, notFound } from '../lib/errors';
import { notify } from '../lib/notify';
import { toLite } from '../lib/serialize';
import { requireAdmin, requireAuth } from '../middleware/auth';
import { adminLimiter } from '../middleware/rateLimit';
import { validate } from '../middleware/validate';
import { Report } from '../models/Social';
import { User } from '../models/User';

/** Minimal moderation surface: selfie verification queue and the open-report queue. */
export const adminRouter = Router();
adminRouter.use(requireAuth, requireAdmin, adminLimiter, (_req, res, next) => {
  res.set('Cache-Control', 'private, no-store');
  next();
});

adminRouter.get(
  '/analytics',
  asyncHandler(async (_req, res) => {
    res.set('Cache-Control', 'private, no-store');
    const today = new Date();
    today.setUTCHours(0, 0, 0, 0);
    const daysAgo = (days: number) => new Date(today.getTime() - days * 86_400_000);
    const liveSince = new Date(Date.now() - 2 * 60_000);
    const retention = async (day: 1 | 7) => {
      // Only include cohorts whose full return day has elapsed.
      const cohort = { 'activity.firstOpenAt': { $gte: daysAgo(30), $lt: daysAgo(day) } };
      const [eligible, returned] = await Promise.all([
        User.countDocuments(cohort),
        User.countDocuments({ ...cohort, [`activity.returnedDay${day}`]: true }),
      ]);
      return { eligible, returned };
    };

    const [totalUsers, newUsers, liveUsers, activeToday, day1, day7, recentUsers, sums] = await Promise.all([
      User.countDocuments(),
      User.countDocuments({ createdAt: { $gte: new Date(Date.now() - 7 * 86_400_000) } }),
      User.countDocuments({ 'activity.lastSeenAt': { $gte: liveSince } }),
      User.countDocuments({ 'activity.lastSeenAt': { $gte: today } }),
      retention(1),
      retention(7),
      User.find({ 'activity.lastSeenAt': { $exists: true } })
        .sort({ 'activity.lastSeenAt': -1 }).limit(100).select('name createdAt activity').lean(),
      User.aggregate<{ total: number }>([{ $group: { _id: null, total: { $sum: '$activity.opens' } } }]),
    ]);

    res.json({
      totalUsers, newUsers, liveUsers, activeToday, day1, day7, opens: sums[0]?.total ?? 0,
      users: recentUsers.flatMap((user) => user.activity ? [{
        id: String(user._id), name: user.name, joinedAt: user.createdAt,
        lastSeenAt: user.activity.lastSeenAt, lastPage: user.activity.lastPage,
        opens: user.activity.opens, recentOpens: user.activity.recentOpens,
        live: user.activity.lastSeenAt >= liveSince,
      }] : []),
    });
  }),
);

adminRouter.get(
  '/verifications',
  asyncHandler(async (_req, res) => {
    const rows = await User.find({ 'verification.status': 'pending' })
      .sort({ 'verification.submittedAt': 1 })
      .limit(50)
      .select('name photos verification')
      .lean();
    res.json({
      items: rows.map((u) => ({
        user: toLite(u),
        submittedAt: u.verification?.submittedAt ?? null,
        selfieUrl: u.verification?.selfiePublicId ? signedPrivateUrl(u.verification.selfiePublicId) : null,
      })),
    });
  }),
);

const reviewParams = z.object({ userId: idSchema });
const reviewBody = z.object({ approve: z.boolean() });

adminRouter.post(
  '/verifications/:userId',
  validate(reviewParams, 'params'),
  validate(reviewBody),
  asyncHandler(async (req, res) => {
    const { userId } = req.params as z.infer<typeof reviewParams>;
    const { approve } = req.body as z.infer<typeof reviewBody>;
    const user = await User.findOne({ _id: userId, 'verification.status': 'pending' });
    if (!user) throw notFound('Nothing to review');

    const selfie = user.verification.selfiePublicId;
    user.verification.status = approve ? 'verified' : 'rejected';
    user.verification.reviewedAt = new Date();
    // The selfie is only needed for the review itself — never keep it afterwards.
    user.verification.selfiePublicId = null;
    await user.save();
    if (selfie) void destroyAssets([selfie], 'image', 'authenticated');

    logger.warn({ adminId: String(req.user!._id), action: approve ? 'verification_approve' : 'verification_reject', targetUserId: userId, ip: req.ip }, 'admin verification review');

    await notify(user._id, 'system', {
      data: {
        message: approve
          ? 'You are verified. Your profile now shows the verified badge.'
          : 'We could not verify your selfie. You can try again from your profile.',
      },
      push: {
        title: approve ? 'Verification approved' : 'Verification update',
        body: approve ? 'Your profile now displays the verified badge.' : 'We could not verify your selfie. Try again in Settings.',
        url: '/profile',
        tag: 'verification',
        channelId: 'general',
        data: { type: 'system' },
      },
    });
    res.json({ ok: true });
  }),
);

adminRouter.get(
  '/reports',
  asyncHandler(async (_req, res) => {
    const rows = await Report.find({ status: 'open' }).sort({ createdAt: -1 }).limit(100).lean();
    const ids = [...new Set(rows.flatMap((r) => [String(r.reporter), String(r.target)]))];
    const users = await User.find({ _id: { $in: ids } }).select('name photos verification discoverable').lean();
    const byId = new Map(users.map((u) => [String(u._id), u]));
    res.json({
      items: rows.map((r) => ({
        id: String(r._id),
        reason: r.reason,
        details: r.details,
        createdAt: r.createdAt,
        reporter: byId.get(String(r.reporter)) ? toLite(byId.get(String(r.reporter))!) : null,
        target: byId.get(String(r.target)) ? { ...toLite(byId.get(String(r.target))!), discoverable: byId.get(String(r.target))!.discoverable } : null,
      })),
    });
  }),
);

const reportParams = z.object({ id: idSchema });
const reportBody = z.object({ hideTarget: z.boolean().default(false) });

adminRouter.post(
  '/reports/:id/review',
  validate(reportParams, 'params'),
  validate(reportBody),
  asyncHandler(async (req, res) => {
    const { id } = req.params as z.infer<typeof reportParams>;
    const { hideTarget } = req.body as z.infer<typeof reportBody>;
    const report = await Report.findOneAndUpdate({ _id: id, status: 'open' }, { $set: { status: 'reviewed' } });
    if (!report) throw notFound('Report not found');
    if (hideTarget) await User.updateOne({ _id: report.target }, { $set: { discoverable: false } });
    logger.warn({ adminId: String(req.user!._id), action: 'report_review', reportId: id, hideTarget, targetUserId: String(report.target), ip: req.ip }, 'admin report review');
    res.json({ ok: true });
  }),
);
