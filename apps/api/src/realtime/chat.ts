import { chatSendSchema } from '@f2s/shared';
import { isObjectId } from '../lib/ids';
import { alertQueuedChat, prepareChat, markChatRead, mutateQueuedText, reactToChat } from '../lib/chat-delivery';
import { AppError } from '../lib/errors';
import { ownsPublicId } from '../lib/uploads';
import { emitToPair } from './bus';
import { pairCtx, pairRoom, type PairzeeSocket } from './context';
import { createLimiter } from './limit';
import { fail, guarded, succeed } from './util';

const sendLimiter = createLimiter(3, 10);
const actionLimiter = createLimiter(10, 20);
const typingLimiter = createLimiter(4, 8);
const readLimiter = createLimiter(8, 12);

export function registerChat(socket: PairzeeSocket) {
  socket.on('disconnect', () => {
    sendLimiter.drop(socket.id);
    actionLimiter.drop(socket.id);
    typingLimiter.drop(socket.id);
    readLimiter.drop(socket.id);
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

        let prepared: Awaited<ReturnType<typeof prepareChat>>;
        try {
          prepared = await prepareChat(ctx.pairId, ctx.userId, ctx.partnerId, p);
        } catch (error) {
          if (error instanceof AppError) return fail(ack, error.message);
          throw error;
        }
        const { dto, fresh } = prepared;
        if (fresh) emitToPair(ctx.pairId, 'chat:message', dto);
        succeed(ack, dto);

        if (fresh) alertQueuedChat(ctx.partnerId, dto);
      },
      1,
    ),
  );

  socket.on(
    'chat:typing',
    guarded('chat:typing', async (p: { typing?: unknown }) => {
      if (typeof p?.typing !== 'boolean' || !typingLimiter.take(socket.id)) return;
      const ctx = await pairCtx(socket);
      if (!ctx) return;
      socket.to(pairRoom(ctx.pairId)).emit('chat:typing', { userId: ctx.userId, pairId: ctx.pairId, typing: p.typing });
    }),
  );

  socket.on(
    'chat:read',
    guarded('chat:read', async (p: { upTo?: unknown }) => {
      if (!isObjectId(p?.upTo) || !readLimiter.take(socket.id)) return;
      const ctx = await pairCtx(socket);
      if (!ctx) return;
      const at = await markChatRead(ctx.pairId, ctx.partnerId, p.upTo);
      if (!at) return;
      socket.to(pairRoom(ctx.pairId)).emit('chat:read', { userId: ctx.userId, pairId: ctx.pairId, upTo: p.upTo, at });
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
      const editedAt = new Date().toISOString();
      if (!await mutateQueuedText(ctx.pairId, ctx.userId, p.id, text, editedAt)) return;
      emitToPair(ctx.pairId, 'chat:message:patch', {
        id: p.id,
        senderId: ctx.userId,
        text,
        editedAt,
      });
    }),
  );

  socket.on(
    'chat:delete',
    guarded('chat:delete', async (p: { id?: unknown }) => {
      if (!actionLimiter.take(socket.id)) return;
      const ctx = await pairCtx(socket);
      if (!ctx || typeof p?.id !== 'string') return;
      if (!await mutateQueuedText(ctx.pairId, ctx.userId, p.id)) return;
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
      const result = await reactToChat(ctx.pairId, ctx.userId, p.id, emoji);
      if (!result) return;
      emitToPair(ctx.pairId, 'chat:message:react', {
        id: p.id, userId: ctx.userId, pairId: ctx.pairId, emoji, ...result,
      });
    }),
  );
}
