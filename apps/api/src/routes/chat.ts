import { Router } from 'express';
import { z } from 'zod';
import { chatSendSchema, idSchema, type MessagePage } from '@twyne/shared';
import { asyncHandler, badRequest } from '../lib/errors';
import { toMessageDTO } from '../lib/messages';
import { ownsPublicId } from '../lib/uploads';
import { requireAuth, requirePaired } from '../middleware/auth';
import { validate } from '../middleware/validate';
import { Message, type IMessage } from '../models/Content';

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

chatRouter.post(
  '/messages',
  validate(chatSendSchema),
  asyncHandler(async (req, res) => {
    const user = req.user!;
    const p = req.body as z.infer<typeof chatSendSchema>;
    const base = { pair: user.pairId!, sender: user._id, clientId: p.clientId };
    let doc: Partial<IMessage>;
    if (p.kind === 'text') {
      doc = { ...base, kind: 'text', text: p.text };
    } else {
      if (!ownsPublicId(p.media.publicId, `twyne/chat/${String(user.pairId)}`)) {
        throw badRequest('Invalid media');
      }
      doc = {
        ...base,
        kind: p.kind,
        text: '',
        media:
          p.kind === 'image'
            ? { kind: 'image', publicId: p.media.publicId, width: p.media.width, height: p.media.height }
            : { kind: 'voice', publicId: p.media.publicId, duration: p.media.duration },
      };
    }

    let msg;
    try {
      msg = await Message.create(doc);
    } catch (err) {
      if ((err as { code?: number }).code === 11000 && p.clientId) {
        msg = await Message.findOne({ pair: user.pairId, sender: user._id, clientId: p.clientId });
      }
      if (!msg) throw err;
    }

    res.status(201).json({ message: toMessageDTO(msg.toObject()) });
  }),
);

chatRouter.post(
  '/read',
  asyncHandler(async (req, res) => {
    const user = req.user!;
    await Message.updateMany(
      { pair: user.pairId, sender: { $ne: user._id }, kind: { $ne: 'system' }, readAt: null },
      { $set: { readAt: new Date() } },
    );
    res.json({ ok: true });
  }),
);
