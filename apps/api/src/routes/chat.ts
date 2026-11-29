import { Router } from 'express';
import { z } from 'zod';
import { chatSendSchema, idSchema, type MessagePage } from '@f2s/shared';
import { asyncHandler, badRequest } from '../lib/errors';
import { buildChatMessageDTO } from '../lib/messages';
import { ownsPublicId } from '../lib/uploads';
import { requireAuth, requirePaired } from '../middleware/auth';
import { validate } from '../middleware/validate';
import { emitToPair } from '../realtime/bus';

export const chatRouter = Router();
chatRouter.use(requireAuth, requirePaired);

const historyQuery = z.object({
  before: idSchema.optional(),
  limit: z.coerce.number().int().min(1).max(50).default(30),
});

/** Chats are stored locally in the user's browser to keep free-tier DB usage zero. */
chatRouter.get(
  '/messages',
  validate(historyQuery, 'query'),
  asyncHandler(async (_req, res) => {
    const body: MessagePage = { items: [], hasMore: false, unread: 0 };
    res.json(body);
  }),
);

chatRouter.post(
  '/messages',
  validate(chatSendSchema),
  asyncHandler(async (req, res) => {
    const user = req.user!;
    const p = req.body as z.infer<typeof chatSendSchema>;
    if ((p.kind === 'image' || p.kind === 'voice') && !ownsPublicId(p.media.publicId, `f2s/chat/${String(user.pairId)}`)) {
      throw badRequest('Invalid media');
    }
    const dto = buildChatMessageDTO(String(user.pairId!), String(user._id), p);
    emitToPair(String(user.pairId!), 'chat:message', dto);
    res.status(201).json({ message: dto });
  }),
);

chatRouter.post(
  '/read',
  asyncHandler(async (_req, res) => {
    res.json({ ok: true });
  }),
);
