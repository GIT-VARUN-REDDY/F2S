import { Router } from 'express';
import type { IceConfig } from '@f2s/shared';
import { env } from '../config/env';
import { asyncHandler } from '../lib/errors';
import { turnCredentials } from '../lib/turn';
import { requireAuth, requirePaired } from '../middleware/auth';

export const callsRouter = Router();
callsRouter.use(requireAuth, requirePaired);

/** ICE servers for WebRTC. TURN credentials are minted per request and expire in an hour. */
callsRouter.get(
  '/ice',
  asyncHandler(async (req, res) => {
    const iceServers: IceConfig['iceServers'] = [];
    if (env.stunUrls.length) iceServers.push({ urls: env.stunUrls });
    if (env.turnUrls.length && env.TURN_SECRET) {
      const { username, credential } = turnCredentials(env.TURN_SECRET, String(req.user!._id), 43_200);
      iceServers.push({ urls: env.turnUrls, username, credential });
    }
    res.set('Cache-Control', 'no-store').json({ iceServers } satisfies IceConfig);
  }),
);
