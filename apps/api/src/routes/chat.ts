import { Router } from 'express';
import { z } from 'zod';
import { idSchema, type MessagePage } from '@twyne/shared';
import { asyncHandler } from '../lib/errors';
import { toMessageDTO } from '../lib/messages';
import { requireAuth, requirePaired } from '../middleware/auth';
import { validate } from '../middleware/validate';
import { Message } from '../models/Content';

export const chatRouter = Router();
chatRouter.use(requireAuth, requirePaired);

const historyQuery = z.object({
  before: idSchema.optional(),
  limit: z.coerce.number().int().min(1).max(50).default(30),
});

/** Newest page first from the database, returned oldest → newest for rendering. */
chatRouter.get(
  '/messages',
  validate(historyQuery, 'query'),
  asyncHandler(async (req, res) => {
    const user = req.user!;
    const { before, limit } = req.query as unknown as z.infer<typeof historyQuery>;

    const rows = await Message.find({ pair: user.pairId, ...(before ? { _id: { $lt: before } } : {}) })
      .sort({ _id: -1 })
      .limit(limit + 1)
      .lean();

    const unread = await Message.countDocuments({
      pair: user.pairId,
      sender: { $ne: user._id },
      kind: { $ne: 'system' },
      readAt: null,
    });

    const body: MessagePage = {
      items: rows.slice(0, limit).reverse().map(toMessageDTO),
      hasMore: rows.length > limit,
      unread,
    };
    res.json(body);
  }),
);
