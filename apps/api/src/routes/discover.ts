import { discoverLivePhotoFilter } from '../lib/live-selfie-policy';
import { Router } from 'express';
import { z } from 'zod';
import {
  compatibilityScore,
  discoverQuerySchema,
  hash32,
  swipeSchema,
  type DiscoverPage,
  type DiscoverQuery,
  type ReactionKind,
} from '@f2s/shared';
import { asyncHandler, notFound, badRequest } from '../lib/errors';
import { decodeCursor, encodeCursor } from '../lib/cursor';
import {
  PROFILE_FIELDS,
  isBlockedBetween,
  buildEligibleFilter,
  hydrateProfiles,
  viewerCtx,
} from '../lib/discover';
import { oid } from '../lib/ids';
import { notify } from '../lib/notify';
import { canRequestMutualLike, mutualLikeSuggestions } from '../lib/mutual-likes';
import { logger } from '../config/logger';
import { emitToUser } from '../realtime/bus';
import { eligibleProfilePhotoFilter } from '../lib/profile-face-policy';
import { coordsOf } from '../lib/serialize';
import { requireAuth, requireOnboarded } from '../middleware/auth';
import { swipeLimiter } from '../middleware/rateLimit';
import { validate } from '../middleware/validate';
import { Swipe } from '../models/Social';
import { User } from '../models/User';

export const discoverRouter = Router();
discoverRouter.use(requireAuth, requireOnboarded);

discoverRouter.get(
  '/mutual-likes',
  asyncHandler(async (req, res) => {
    res.set('Cache-Control', 'private, no-store');
    res.json({ items: await mutualLikeSuggestions(req.user!._id) });
  }),
);

/** The deck: real, onboarded, unpaired people, newest-active first, cursor-paginated. */
discoverRouter.get(
  '/',
  validate(discoverQuerySchema, 'query'),
  asyncHandler(async (req, res) => {
    const viewer = req.user!;
    const q = req.query as unknown as DiscoverQuery;

    const { filter, locationMissing } = await buildEligibleFilter(viewer, q);
    const cursor = decodeCursor(q.cursor);
    const query = cursor
      ? {
          $and: [
            filter,
            {
              $or: [
                { lastActiveAt: { $lt: new Date(cursor.t) } },
                { lastActiveAt: new Date(cursor.t), _id: { $lt: oid(cursor.id) } },
              ],
            },
          ],
        }
      : filter;

    const rows = await User.find(query)
      .sort({ lastActiveAt: -1, _id: -1 })
      .limit(q.limit + 1)
      .select(PROFILE_FIELDS)
      .lean();

    const page = rows.slice(0, q.limit);
    const last = page[page.length - 1];
    const body: DiscoverPage = {
      items: await hydrateProfiles(viewer, page),
      nextCursor: rows.length > q.limit && last ? encodeCursor(last.lastActiveAt, String(last._id)) : null,
      locationMissing,
    };
    res.json(body);
  }),
);

/** One hand-picked person per day: the best of the viewer's top matches, stable until midnight UTC. */
discoverRouter.get(
  '/daily',
  asyncHandler(async (req, res) => {
    const viewer = req.user!;
    const today = new Date().toISOString().slice(0, 10);

    const { filter } = await buildEligibleFilter(viewer, {});
    if (viewer.dailyPick?.date === today) {
      // Re-check today's pick against the viewer's current gender and "I want to meet":
      // changing either mid-day must not keep showing someone who no longer matches.
      const still = await User.findOne({ $and: [filter, { _id: viewer.dailyPick.userId }] })
        .select(PROFILE_FIELDS)
        .lean();
      if (still) {
        return res.json({ profile: (await hydrateProfiles(viewer, [still]))[0] });
      }
    }

    const pool = await User.find(filter).sort({ lastActiveAt: -1 }).limit(80).select(PROFILE_FIELDS).lean();
    if (pool.length === 0) return res.json({ profile: null });

    const me = viewerCtx(viewer);
    const ranked = pool
      .map((u) => ({
        u,
        score: compatibilityScore(me, { interests: u.interests ?? [], dob: u.dob ?? null, coords: coordsOf(u) }),
      }))
      .sort((a, b) => b.score - a.score)
      .slice(0, 5);
    const pick = ranked[hash32(`${viewer._id}:${today}`) % ranked.length]!.u;

    await User.updateOne({ _id: viewer._id }, { $set: { dailyPick: { date: today, userId: pick._id } } });
    res.json({ profile: (await hydrateProfiles(viewer, [pick]))[0] });
  }),
);

/** Skip, wave or heart. Waves and hearts notify the other person once. */
discoverRouter.post(
  '/swipe',
  swipeLimiter,
  validate(swipeSchema),
  asyncHandler(async (req, res) => {
    const viewer = req.user!;
    const { userId, action } = req.body as z.infer<typeof swipeSchema>;
    if (userId === String(viewer._id)) throw badRequest("You can't react to yourself");

    const [target, blocked] = await Promise.all([
      User.findOne({ _id: userId, onboarded: true, ...eligibleProfilePhotoFilter(), ...discoverLivePhotoFilter() }).select('_id pairId').lean(),
      isBlockedBetween(viewer._id, userId),
    ]);
    if (!target || blocked) throw notFound('Profile not found');

    const previous = await Swipe.findOneAndUpdate(
      { from: viewer._id, to: userId },
      { $set: { action } },
      { upsert: true, new: false },
    );

    const fresh = !previous || previous.action !== action;
    if (action !== 'skip' && fresh && !target.pairId) {
      const reaction: ReactionKind = action;
      await notify(userId, 'reaction', {
        actorId: viewer._id,
        data: { reaction },
        push: {
          title: reaction === 'heart' ? `${viewer.name} sent you a heart` : `${viewer.name} waved at you`,
          body: 'Open Pairzee to view their profile.',
          url: '/discover',
          tag: 'reaction',
          channelId: 'reactions',
          data: { type: 'reaction', reaction, actorId: String(viewer._id) },
        },
      });
    }
    if (fresh && action === 'heart' && !viewer.pairId && !target.pairId) {
      // No payload, push, or stored alert: only both currently eligible
      // confirmed participants get a prompt to re-read their own suggestions.
      void canRequestMutualLike(viewer._id, target._id).then((mutual) => {
        if (!mutual) return;
        emitToUser(String(viewer._id), 'discover:mutual-likes-changed');
        emitToUser(String(target._id), 'discover:mutual-likes-changed');
      }).catch(() => logger.warn('Mutual likes refresh hint was not sent'));
    }
    res.json({ ok: true });
  }),
);

/** Rewinds the most recent skip and hands the profile back so the deck can re-insert it. */
discoverRouter.post(
  '/undo',
  asyncHandler(async (req, res) => {
    const viewer = req.user!;
    const last = await Swipe.findOneAndDelete({ from: viewer._id, action: 'skip' }, { sort: { createdAt: -1 } });
    if (!last) return res.json({ profile: null });

    const [user, blocked] = await Promise.all([
      User.findOne({ _id: last.to, onboarded: true, discoverable: true, pairId: null, ...eligibleProfilePhotoFilter(), ...discoverLivePhotoFilter() }).select(PROFILE_FIELDS).lean(),
      isBlockedBetween(viewer._id, last.to),
    ]);
    if (!user || blocked) return res.json({ profile: null });
    res.json({ profile: (await hydrateProfiles(viewer, [user]))[0] });
  }),
);
