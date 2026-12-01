import { z } from 'zod';
import type { CallEndReason, CallMode } from '@f2s/shared';
import { postSystemMessage } from '../lib/messages';
import { sendPush } from '../lib/push';
import { User } from '../models/User';
import { emitToPair, emitToUser, isUserOnline, onPairEnded, type PairzeeServer } from './bus';
import { pairCtx, pairIdOf, userRoom, type PairzeeSocket } from './context';
import { createLimiter } from './limit';
import { fail, guarded, succeed } from './util';

interface Call {
  mode: CallMode;
  from: string;
  to: string;
  state: 'ringing' | 'active';
  startedAt: number | null;
  timer: NodeJS.Timeout | null;
}

const RING_MS = 45_000;
const RING_DISCONNECT_GRACE_MS = 10_000;
const ACTIVE_DISCONNECT_GRACE_MS = 120_000;

/** One call per pair, held in memory (see README: realtime state is instance-local). */
const calls = new Map<string, Call>();
const disconnectTimers = new Map<string, NodeJS.Timeout>();
const signalLimiter = createLimiter(160, 400);

const clearDisconnectTimer = (pairId: string, userId?: string) => {
  if (userId) {
    const key = `${pairId}:${userId}`;
    const t = disconnectTimers.get(key);
    if (t) clearTimeout(t);
    disconnectTimers.delete(key);
    return;
  }
  for (const [k, t] of disconnectTimers.entries()) {
    if (k.startsWith(`${pairId}:`)) {
      clearTimeout(t);
      disconnectTimers.delete(k);
    }
  }
};

const signalSchema = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('offer'), sdp: z.string().min(1).max(20_000) }),
  z.object({ kind: z.literal('answer'), sdp: z.string().min(1).max(20_000) }),
  z.object({ kind: z.literal('restart') }),
  z.object({
    kind: z.literal('candidate'),
    candidate: z.object({
      candidate: z.string().max(2_000),
      sdpMid: z.string().max(64).nullable().optional(),
      sdpMLineIndex: z.number().int().min(0).max(64).nullable().optional(),
      usernameFragment: z.string().max(64).nullable().optional(),
    }),
  }),
]);
const mediaSchema = z.object({ audio: z.boolean(), video: z.boolean() });

const clock = (sec: number) => `${Math.floor(sec / 60)}:${String(sec % 60).padStart(2, '0')}`;

function summary(c: Call, reason: CallEndReason, sec: number): string {
  const kind = c.mode === 'video' ? 'video' : 'voice';
  switch (reason) {
    case 'ended':
      return `Ended a ${kind} call (${clock(sec)})`;
    case 'missed':
      return `Missed ${kind} call`;
    case 'declined':
      return `${kind[0]!.toUpperCase()}${kind.slice(1)} call declined`;
    case 'cancelled':
      return `${kind[0]!.toUpperCase()}${kind.slice(1)} call cancelled`;
    case 'disconnected':
      return `${kind[0]!.toUpperCase()}${kind.slice(1)} call dropped (${clock(sec)})`;
    default:
      return `${kind[0]!.toUpperCase()}${kind.slice(1)} call failed`;
  }
}

function endCall(pairId: string, reason: CallEndReason, by: string | null) {
  const c = calls.get(pairId);
  if (!c) return;
  if (c.timer) clearTimeout(c.timer);
  clearDisconnectTimer(pairId);
  calls.delete(pairId);
  const durationSec = c.startedAt ? Math.round((Date.now() - c.startedAt) / 1000) : 0;
  emitToPair(pairId, 'call:ended', { reason, by, durationSec });
  void postSystemMessage(pairId, summary(c, reason, durationSec)).catch(() => undefined);
}

export function initCalls() {
  onPairEnded((pairId) => {
    const c = calls.get(pairId);
    if (c?.timer) clearTimeout(c.timer);
    clearDisconnectTimer(pairId);
    calls.delete(pairId);
  });
}

export function registerCalls(io: PairzeeServer, socket: PairzeeSocket) {
  const userId = socket.data.userId;
  if (socket.data.initialPairId) clearDisconnectTimer(socket.data.initialPairId, userId);
  void socket.data.ready.then(() => {
    const pid = pairIdOf(socket);
    if (pid) clearDisconnectTimer(pid, userId);
  });

  socket.on(
    'call:invite',
    guarded(
      'call:invite',
      async (raw: unknown, ack: unknown) => {
        const ctx = await pairCtx(socket);
        if (!ctx) return fail(ack, 'You need a pair to call');
        const parsed = z.object({ mode: z.enum(['audio', 'video']) }).safeParse(raw);
        if (!parsed.success) return fail(ack, 'Invalid call');
        if (calls.has(ctx.pairId)) return fail(ack, 'A call is already in progress');
        const online = await isUserOnline(ctx.partnerId);
        if (!online) {
          const target = await User.findById(ctx.partnerId).select('+fcmTokens +pushSubscriptions settings').lean();
          const canWake = Boolean(
            target && !target.settings?.dnd && ((target.fcmTokens?.length ?? 0) > 0 || (target.pushSubscriptions?.length ?? 0) > 0),
          );
          if (!canWake) return fail(ack, 'Your pair is offline right now');
        }

        const call: Call = {
          mode: parsed.data.mode,
          from: ctx.userId,
          to: ctx.partnerId,
          state: 'ringing',
          startedAt: null,
          timer: null,
        };
        call.timer = setTimeout(() => endCall(ctx.pairId, 'missed', null), RING_MS);
        calls.set(ctx.pairId, call);

        emitToUser(ctx.partnerId, 'call:incoming', { mode: call.mode, from: ctx.userId });
        if (!online) {
          const caller = await User.findById(ctx.userId).select('name').lean();
          void sendPush(ctx.partnerId, {
            title: `${caller?.name ?? 'Your pair'} is ${call.mode === 'video' ? 'video ' : ''}calling`,
            body: 'Open Pairzee to answer.',
            url: '/pair',
            tag: 'call',
            channelId: 'calls',
            data: { type: 'call', mode: call.mode, from: ctx.userId, pairId: ctx.pairId },
          }).catch(() => undefined);
        }
        succeed(ack);
      },
      1,
    ),
  );

  socket.on(
    'call:accept',
    guarded(
      'call:accept',
      async (ack: unknown) => {
        const ctx = await pairCtx(socket);
        const call = ctx && calls.get(ctx.pairId);
        if (!ctx || !call || call.to !== ctx.userId || call.state !== 'ringing') return fail(ack, 'This call is no longer available');
        if (call.timer) clearTimeout(call.timer);
        call.timer = null;
        call.state = 'active';
        call.startedAt = Date.now();
        // The caller creates the WebRTC offer once it hears this.
        emitToUser(call.from, 'call:accepted');
        succeed(ack);
      },
      0,
    ),
  );

  socket.on(
    'call:end',
    guarded('call:end', async () => {
      const ctx = await pairCtx(socket);
      const call = ctx && calls.get(ctx.pairId);
      if (!ctx || !call) return;
      const reason: CallEndReason =
        call.state === 'active' ? 'ended' : call.from === ctx.userId ? 'cancelled' : 'declined';
      endCall(ctx.pairId, reason, ctx.userId);
    }),
  );

  socket.on(
    'call:signal',
    guarded('call:signal', async (raw: unknown) => {
      if (!signalLimiter.take(socket.id)) return;
      const ctx = await pairCtx(socket);
      const call = ctx && calls.get(ctx.pairId);
      if (!ctx || !call) return;
      const parsed = signalSchema.safeParse(raw);
      if (!parsed.success) return;
      emitToUser(ctx.partnerId, 'call:signal', parsed.data);
    }),
  );

  socket.on(
    'call:media',
    guarded('call:media', async (raw: unknown) => {
      const ctx = await pairCtx(socket);
      const parsed = mediaSchema.safeParse(raw);
      if (!ctx || !calls.has(ctx.pairId) || !parsed.success) return;
      emitToUser(ctx.partnerId, 'call:media', parsed.data);
    }),
  );

  socket.on('disconnecting', () => {
    const pairId = pairIdOf(socket);
    if (!pairId) return;
    const activeCall = calls.get(pairId);
    if (!activeCall || (activeCall.from !== userId && activeCall.to !== userId)) return;

    const grace = activeCall.state === 'active' ? ACTIVE_DISCONNECT_GRACE_MS : RING_DISCONNECT_GRACE_MS;
    const key = `${pairId}:${userId}`;
    clearDisconnectTimer(pairId, userId);
    const t = setTimeout(() => {
      disconnectTimers.delete(key);
      const call = calls.get(pairId);
      if (!call || (call.from !== userId && call.to !== userId)) return;
      void io
        .in(userRoom(userId))
        .fetchSockets()
        .then((left) => {
          if (left.length === 0) endCall(pairId, call.state === 'active' ? 'disconnected' : 'cancelled', userId);
        });
    }, grace);
    t.unref();
    disconnectTimers.set(key, t);
  });

  socket.on('disconnect', () => signalLimiter.drop(socket.id));
}
