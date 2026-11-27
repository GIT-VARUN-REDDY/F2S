import { Router } from 'express';
import type { BrowserSessionResponse } from '@twyne/shared';
import { env } from '../config/env';
import { asyncHandler, notFound } from '../lib/errors';
import { signWorkerToken } from '../lib/tokens';
import { requireAuth, requirePaired } from '../middleware/auth';
import { Pair } from '../models/Pair';
import { User } from '../models/User';

export const browserRouter = Router();
browserRouter.use(requireAuth, requirePaired);

/** Mints a short-lived ticket the browser worker verifies with the shared secret. */
browserRouter.post(
  '/session',
  asyncHandler(async (req, res) => {
    const user = req.user!;
    const pair = await Pair.findOne({ _id: user.pairId, status: 'active' }).select('members').lean();
    if (!pair) throw notFound('Pair not found', 'NOT_PAIRED');

    const members = pair.members.map(String) as [string, string];
    const people = await User.find({ _id: { $in: members } }).select('name').lean();
    const names = Object.fromEntries(people.map((p) => [String(p._id), p.name]));

    const body: BrowserSessionResponse = {
      url: env.WORKER_URL,
      token: signWorkerToken(String(user._id), { pid: String(pair._id), members, names }),
    };
    res.json(body);
  }),
);
