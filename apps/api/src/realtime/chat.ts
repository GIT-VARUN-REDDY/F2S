import { chatSendSchema } from '@f2s/shared';
import { logger } from '../config/logger';
import { isObjectId } from '../lib/ids';
import { buildChatMessageDTO } from '../lib/messages';
import { sendPush } from '../lib/push';
import { ownsPublicId } from '../lib/uploads';
import { User } from '../models/User';
import { emitToPair, isUserOnline } from './bus';
import { pairCtx, pairRoom, type PairzeeSocket } from './context';
import { createLimiter } from './limit';
import { fail, guarded, succeed } from './util';

const sendLimiter = createLimiter(3, 10);
const actionLimiter = createLimiter(10, 20);

export function registerChat(socket: PairzeeSocket) {
  socket.on('disconnect', () => {
    sendLimiter.drop(socket.id);
    actionLimiter.drop(socket.id);
  });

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
        if ((p.kind === 'image' || p.kind === 'voice') && !ownsPublicId(p.media.publicId, `f2s/chat/${ctx.pairId}`)) {
          return fail(ack, 'Invalid media');
        }

        const dto = buildChatMessageDTO(ctx.pairId, ctx.userId, p);
        emitToPair(ctx.pairId, 'chat:message', dto);
        succeed(ack, dto);

        if (!(await isUserOnline(ctx.partnerId))) {
          const sender = await User.findById(ctx.userId).select('name').lean();
          void sendPush(ctx.partnerId, {
            title: sender?.name ?? 'Your pair',
            body: p.kind === 'text' ? p.text.slice(0, 120) : p.kind === 'image' ? 'Sent a photo' : p.kind === 'voice' ? 'Sent a voice note' : p.kind === 'sticker' ? 'Sent a sticker' : 'Sent a GIF',
            url: '/pair',
            tag: 'chat',
            channelId: 'messages',
            data: { type: 'chat', senderId: ctx.userId, pairId: ctx.pairId },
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
      socket.to(pairRoom(ctx.pairId)).emit('chat:read', { userId: ctx.userId, upTo: p.upTo, at: new Date().toISOString() });
    }),
  );

  socket.on(
    'chat:edit',
    guarded('chat:edit', async (p: { id?: unknown; text?: unknown }) => {
      if (!actionLimiter.take(socket.id)) return;
      const ctx = await pairCtx(socket);
      if (!ctx || typeof p?.id !== 'string' || typeof p?.text !== 'string') return;
      const text = p.text.trim();
      if (!text || text.length > 2000) return;
      emitToPair(ctx.pairId, 'chat:message:patch', {
        id: p.id,
        senderId: ctx.userId,
        text,
        editedAt: new Date().toISOString(),
      });
    }),
  );

  socket.on(
    'chat:delete',
    guarded('chat:delete', async (p: { id?: unknown }) => {
      if (!actionLimiter.take(socket.id)) return;
      const ctx = await pairCtx(socket);
      if (!ctx || typeof p?.id !== 'string') return;
      emitToPair(ctx.pairId, 'chat:message:delete', { id: p.id, senderId: ctx.userId });
    }),
  );

  socket.on(
    'chat:react',
    guarded('chat:react', async (p: { id?: unknown; emoji?: unknown }) => {
      if (!actionLimiter.take(socket.id)) return;
      const ctx = await pairCtx(socket);
      if (!ctx || typeof p?.id !== 'string' || typeof p?.emoji !== 'string') return;
      const emoji = p.emoji.trim();
      if (!emoji || emoji.length > 16) return;
      emitToPair(ctx.pairId, 'chat:message:react', { id: p.id, userId: ctx.userId, emoji });
    }),
  );
}
