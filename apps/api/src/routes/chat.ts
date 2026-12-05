import { Router } from 'express';
import { z } from 'zod';
import { chatSendSchema, idSchema, type MessagePage } from '@f2s/shared';
import { asyncHandler, badRequest } from '../lib/errors';
import { activeChatPartner, alertQueuedChat, prepareChat, previewChatPage } from '../lib/chat-delivery';
import { ownsPublicId } from '../lib/uploads';
import { requireAuth, requirePaired } from '../middleware/auth';
import { chatSendLimiter } from '../middleware/rateLimit';
import { validate } from '../middleware/validate';
import { emitToPair } from '../realtime/bus';

export const chatRouter = Router();
chatRouter.use(requireAuth, requirePaired);

const historyQuery = z.object({
  before: idSchema.optional(),
  limit: z.coerce.number().int().min(1).max(50).default(30),
});

/** Rehydrates the active pair's bounded delivery mailbox when enabled. */
chatRouter.get(
  '/messages',
  validate(historyQuery, 'query'),
  asyncHandler(async (req, res) => {
    const pairId = String(req.user!.pairId);
    await activeChatPartner(pairId, String(req.user!._id));
    const { before, limit } = historyQuery.parse(req.query);
    const body: MessagePage = await previewChatPage(pairId, limit, before);
    res.json(body);
  }),
);

chatRouter.post(
  '/messages',
  chatSendLimiter,
  validate(chatSendSchema),
  asyncHandler(async (req, res) => {
    const user = req.user!;
    const p = req.body as z.infer<typeof chatSendSchema>;
    if ((p.kind === 'image' || p.kind === 'voice') && !ownsPublicId(p.media.publicId, `f2s/chat/${String(user.pairId)}`)) {
      throw badRequest('Invalid media');
    }
    const pairId = String(user.pairId);
    const senderId = String(user._id);
    const partnerId = await activeChatPartner(pairId, senderId);
    const { dto, fresh } = await prepareChat(pairId, senderId, partnerId, p);
    if (fresh) emitToPair(pairId, 'chat:message', dto);
    if (fresh) alertQueuedChat(partnerId, dto);
    res.status(201).json({ message: dto });
  }),
);

chatRouter.post(
  '/read',
  asyncHandler(async (_req, res) => {
    res.json({ ok: true });
  }),
);
