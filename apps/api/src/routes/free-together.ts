import { Router } from 'express';
import { asyncHandler } from '../lib/errors';
import { availabilitySchema, assertAvailabilityPair, freeTogetherResponse, type AvailabilityInput } from '../lib/free-together';
import { currentFreeTogetherScope, loadFreeTogether, reconcileFreeTogetherInvitations, saveFreeTogether } from '../lib/free-together-storage';
import { requireAuth, requireOnboarded, requirePaired } from '../middleware/auth';
import { availabilityLimiter } from '../middleware/rateLimit';
import { validate } from '../middleware/validate';

export const freeTogetherRouter = Router();
freeTogetherRouter.use(requireAuth, requireOnboarded, requirePaired, (_req, res, next) => {
  res.set('Cache-Control', 'private, no-store');
  next();
});

freeTogetherRouter.get('/', asyncHandler(async (req, res) => {
  const scope = await currentFreeTogetherScope(req.user!._id, req.user!.pairId);
  const state = await loadFreeTogether(scope);
  const attempted = await reconcileFreeTogetherInvitations(scope, state);
  res.json(freeTogetherResponse(scope, attempted ? await loadFreeTogether(scope) : state, new Date()));
}));

freeTogetherRouter.put('/', validate(availabilitySchema), availabilityLimiter, asyncHandler(async (req, res) => {
  const scope = await currentFreeTogetherScope(req.user!._id, req.user!.pairId);
  const input = req.body as AvailabilityInput;
  assertAvailabilityPair(scope, input);
  const state = await saveFreeTogether(scope, input);
  await reconcileFreeTogetherInvitations(scope, state);
  res.json(freeTogetherResponse(scope, await loadFreeTogether(scope), new Date()));
}));
