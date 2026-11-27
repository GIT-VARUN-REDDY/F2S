import { chatSendSchema } from '@twyne/shared';
import { logger } from '../config/logger';
import { isObjectId } from '../lib/ids';
import { toMessageDTO } from '../lib/messages';
import { sendPush } from '../lib/push';
import { ownsPublicId } from '../lib/uploads';
import { Message, type IMessage } from '../models/Content';
import { User } from '../models/User';
import { emitToPair, isUserOnline } from './bus';
import { pairCtx, pairRoom, type TwyneSocket } from './context';
import { createLimiter } from './limit';
import { fail, guarded, succeed } from './util';

const sendLimiter = createLimiter(3, 10);

export function registerChat(socket: TwyneSocket) {
  socket.on('disconnect', () => sendLimiter.drop(socket.id));

  socket.on(
    'chat:send',
    guarded(
      'chat:send',
      async (raw: unknown, ack: unknown) => {
        const ctx = await pairCtx(socket);
        if (!ctx) return fail(ack, 'You need a pair to chat');
        if (!sendLimiter.take(socket.id)) return fail(ack, 'You are sending messages too fast');

        const parsed = chatSendSchema.safeParse(raw);
        if (!parsed.success) return fail(ack, parsed.error.issues[0]?.message ?? 'Invalid message');
        const p = parsed.data;

        const base = { pair: ctx.pairId, sender: ctx.userId, clientId: p.clientId };
        let doc: Partial<IMessage>;
        if (p.kind === 'text') {
          doc = { ...base, kind: 'text', text: p.text } as Partial<IMessage>;
        } else {
          if (!ownsPublicId(p.media.publicId, `twyne/chat/${ctx.pairId}`)) return fail(ack, 'Invalid media');
          doc = {
            ...base,
            kind: p.kind,
            text: '',
            media:
              p.kind === 'image'
                ? { kind: 'image', publicId: p.media.publicId, width: p.media.width, height: p.media.height }
                : { kind: 'voice', publicId: p.media.publicId, duration: p.media.duration },
          } as Partial<IMessage>;
        }

        let msg;
        try {
          msg = await Message.create(doc);
        } catch (err) {
          // A retried send with the same clientId is idempotent: return the original.
          if ((err as { code?: number }).code === 11000 && p.clientId) {
            msg = await Message.findOne({ pair: ctx.pairId, sender: ctx.userId, clientId: p.clientId });
          }
          if (!msg) throw err;
        }

        const dto = toMessageDTO(msg.toObject());
        emitToPair(ctx.pairId, 'chat:message', dto);
        succeed(ack, dto);

        if (!(await isUserOnline(ctx.partnerId))) {
          const sender = await User.findById(ctx.userId).select('name').lean();
          void sendPush(ctx.partnerId, {
            title: sender?.name ?? 'Your pair',
            body: p.kind === 'text' ? p.text.slice(0, 120) : p.kind === 'image' ? 'Sent a photo' : 'Sent a voice note',
            url: '/pair',
            tag: 'chat',
          }).catch((err) => logger.debug({ err }, 'chat push failed'));
        }
      },
      1,
    ),
  );

  socket.on(
    'chat:typing',
    guarded('chat:typing', async (p: { typing?: unknown }) => {
      const ctx = await pairCtx(socket);
      if (!ctx || typeof p?.typing !== 'boolean') return;
      socket.to(pairRoom(ctx.pairId)).emit('chat:typing', { userId: ctx.userId, typing: p.typing });
    }),
  );

  socket.on(
    'chat:read',
    guarded('chat:read', async (p: { upTo?: unknown }) => {
      const ctx = await pairCtx(socket);
      if (!ctx || !isObjectId(p?.upTo)) return;
      const at = new Date();
      const res = await Message.updateMany(
        { pair: ctx.pairId, sender: { $ne: ctx.userId }, readAt: null, _id: { $lte: p.upTo } },
        { $set: { readAt: at } },
      );
      if (res.modifiedCount > 0) {
        socket.to(pairRoom(ctx.pairId)).emit('chat:read', { userId: ctx.userId, upTo: p.upTo, at: at.toISOString() });
      }
    }),
  );
}
