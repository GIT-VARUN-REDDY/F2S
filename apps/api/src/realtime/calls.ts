import { randomUUID } from 'node:crypto';
import { z } from 'zod';
import type { CallEndReason, CallMode } from '@f2s/shared';
import { postSystemMessage } from '../lib/messages';
import { eligibleProfilePhotoFilter } from '../lib/profile-face-policy';
import { sendPush } from '../lib/push';
import { env } from '../config/env';
import { hasFcmDevice } from '../models/FcmDevice';
import { User } from '../models/User';
import { emitToPair, emitToUser, isUserOnline, onPairEnded, type PairzeeServer } from './bus';
import { pairCtx, pairIdOf, userRoom, type PairCtx, type PairzeeSocket } from './context';
import { createLimiter } from './limit';
import { fail, guarded, succeed } from './util';

interface Call {
  id: string;
  pushTimer: NodeJS.Timeout | null;
  ringShown: boolean;
  pushStarted: boolean;
  ringExpiresAt: number;
  ringOrder: number;
  mode: CallMode;
  from: string;
  to: string;
  state: 'ringing' | 'active';
  startedAt: number | null;
  holdBy: Map<string, boolean>;
  timer: NodeJS.Timeout | null;
}

const RING_MS = 45_000;
const RING_PUSH_GRACE_MS = 1_500;
const RING_DISCONNECT_GRACE_MS = 10_000;
const ACTIVE_DISCONNECT_GRACE_MS = 120_000;

/** One call per pair, held in memory (see README: realtime state is instance-local). */
const calls = new Map<string, Call>();
let lastRingOrder = 0;

// Socket.IO ringing state is single-process; assign each accepted ring a
// strictly increasing order independently of when Firebase delivers it.
function nextRingOrder(now: number) {
  lastRingOrder = Math.max(now, lastRingOrder + 1);
  return lastRingOrder;
}
const disconnectTimers = new Map<string, NodeJS.Timeout>();
const signalLimiter = createLimiter(160, 400);

function participantCall(ctx: PairCtx): Call | undefined {
  const call = calls.get(ctx.pairId);
  if (!call) return;
  if ((call.from === ctx.userId && call.to === ctx.partnerId) ||
      (call.to === ctx.userId && call.from === ctx.partnerId)) return call;
}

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
const holdSchema = z.object({ callId: z.string().uuid(), systemHold: z.boolean() }).strict();
const holdRoom = (userId: string) => `call-hold:${userId}`;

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

function clearPushTimer(call: Call) {
  if (call.pushTimer) clearTimeout(call.pushTimer);
  call.pushTimer = null;
}

function dismissNativeRing(pairId: string, call: Call) {
  if (!call.pushStarted || call.ringExpiresAt <= Date.now()) return;
  void sendPush(call.to, {
    title: '', body: '', url: '/pair',
    channelId: 'calls', nativeCall: 'dismiss',
    eventId: call.id, expiresAt: call.ringExpiresAt + 2_000,
    data: { pairId, callId: call.id, ringOrder: String(call.ringOrder) },
  }).catch(() => undefined);
}

function endCall(pairId: string, reason: CallEndReason, by: string | null) {
  const c = calls.get(pairId);
  if (!c) return;
  if (c.timer) clearTimeout(c.timer);
  clearPushTimer(c);
  clearDisconnectTimer(pairId);
  calls.delete(pairId);
  dismissNativeRing(pairId, c);
  const durationSec = c.startedAt ? Math.round((Date.now() - c.startedAt) / 1000) : 0;
  emitToPair(pairId, 'call:ended', { reason, by, durationSec });
  void postSystemMessage(pairId, summary(c, reason, durationSec)).catch(() => undefined);
}

export function initCalls() {
  onPairEnded((pairId) => {
    const c = calls.get(pairId);
    if (c?.timer) clearTimeout(c.timer);
    if (c) {
      clearPushTimer(c);
      dismissNativeRing(pairId, c);
    }
    clearDisconnectTimer(pairId);
    calls.delete(pairId);
  });
}

function incomingInvite(call: Call) {
  return {
    mode: call.mode, from: call.from, callId: call.id,
    expiresAt: call.ringExpiresAt, ringOrder: call.ringOrder,
  };
}

export function registerCalls(io: PairzeeServer, socket: PairzeeSocket) {
  const userId = socket.data.userId;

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
        if (env.PROFILE_FACE_GATE_ENABLED && !(await User.exists({
          _id: ctx.partnerId, ...eligibleProfilePhotoFilter(),
        }))) return fail(ack, 'Your pair needs to update their profile photo before calls.');
        const online = await isUserOnline(ctx.partnerId);
        if (!online) {
          const target = await User.findById(ctx.partnerId).select('+pushSubscriptions settings').lean();
          const canWake = Boolean(
            target && !target.settings?.dnd && (
              (env.fcmEnabled && await hasFcmDevice(ctx.partnerId)) ||
              (env.pushEnabled && (target.pushSubscriptions?.length ?? 0) > 0)
            ),
          );
          if (!canWake) return fail(ack, 'Your pair is offline right now');
        }

        // Online/push lookups yield. Claim the pair only after checking again so a
        // crossed invite cannot overwrite another call or leave a stale ring timeout.
        if (!socket.connected || pairIdOf(socket) !== ctx.pairId) return fail(ack, 'You need a pair to call');
        if (calls.has(ctx.pairId)) return fail(ack, 'A call is already in progress');

        const ringStartedAt = Date.now();
        const ringExpiresAt = ringStartedAt + RING_MS;
        const call: Call = {
          id: randomUUID(),
          pushTimer: null,
          ringShown: false,
          pushStarted: false,
          ringExpiresAt,
          ringOrder: nextRingOrder(ringStartedAt),
          mode: parsed.data.mode,
          from: ctx.userId,
          to: ctx.partnerId,
          state: 'ringing',
          startedAt: null,
          holdBy: new Map(),
          timer: null,
        };
        call.timer = setTimeout(() => {
          if (calls.get(ctx.pairId) === call) endCall(ctx.pairId, 'missed', null);
        }, RING_MS);
        call.timer.unref();
        calls.set(ctx.pairId, call);

        // Acknowledge before the callee can accept; push is a best-effort wakeup.
        succeed(ack, { callId: call.id });
        emitToUser(ctx.partnerId, 'call:incoming', incomingInvite(call));
        const shouldPush = () =>
          calls.get(ctx.pairId) === call && call.state === 'ringing' && !call.ringShown
          && Date.now() < ringExpiresAt;
        const pushIfUnshown = async () => {
          if (!shouldPush()) return;
          call.pushStarted = true;
          await sendPush(ctx.partnerId, {
            title: 'Incoming Pairzee call',
            body: 'Open Pairzee to answer.',
            url: '/pair',
            tag: `call:${call.id}`,
            eventId: call.id,
            channelId: 'calls',
            nativeCall: 'ring',
            expiresAt: ringExpiresAt,
            // `from` is a reserved FCM key; caller identity comes from authenticated signaling.
            data: { type: 'call', mode: call.mode, pairId: ctx.pairId, callId: call.id, ringOrder: String(call.ringOrder) },
          }, shouldPush);
        };
        if (online) {
          call.pushTimer = setTimeout(() => {
            call.pushTimer = null;
            void pushIfUnshown().catch(() => undefined);
          }, RING_PUSH_GRACE_MS);
          call.pushTimer.unref();
        } else {
          void pushIfUnshown().catch(() => undefined);
        }
      },
      1,
    ),
  );

  socket.on('call:ring-shown', guarded('call:ring-shown', async (raw: unknown) => {
    const parsed = z.object({ callId: z.string().uuid() }).safeParse(raw);
    if (!parsed.success) return;
    await socket.data.ready;
    const pairId = pairIdOf(socket);
    const call = pairId && calls.get(pairId);
    // Only the intended callee can confirm this specific active ring.
    if (!call || call.id !== parsed.data.callId || call.to !== userId || call.state !== 'ringing') return;
    call.ringShown = true;
    clearPushTimer(call);
  }));

  socket.on(
    'call:respond-native',
    guarded(
      'call:respond-native',
      async (raw: unknown, ack: unknown) => {
        const parsed = z.object({ callId: z.string().uuid(), answer: z.boolean() }).strict().safeParse(raw);
        if (!parsed.success) return fail(ack, 'Invalid call response');
        const ctx = await pairCtx(socket);
        const call = ctx && participantCall(ctx);
        if (!ctx || !call || call.to !== ctx.userId || call.state !== 'ringing' ||
            call.id !== parsed.data.callId || Date.now() >= call.ringExpiresAt) {
          return fail(ack, 'This call is no longer available');
        }
        if (!parsed.data.answer) {
          succeed(ack);
          endCall(ctx.pairId, 'declined', ctx.userId);
          return;
        }
        if (call.timer) clearTimeout(call.timer);
        clearPushTimer(call);
        call.timer = null;
        call.state = 'active';
        dismissNativeRing(ctx.pairId, call);
        call.startedAt = Date.now();
        succeed(ack);
        emitToUser(call.from, 'call:accepted');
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
        const call = ctx && participantCall(ctx);
        if (!ctx || !call || call.to !== ctx.userId || call.state !== 'ringing') return fail(ack, 'This call is no longer available');
        if (call.timer) clearTimeout(call.timer);
        clearPushTimer(call);
        call.timer = null;
        call.state = 'active';
        dismissNativeRing(ctx.pairId, call);
        call.startedAt = Date.now();
        // Queue the callee's acknowledgement before prompting the caller to offer.
        // Clients still need to queue signals while initializing native WebRTC.
        succeed(ack);
        emitToUser(call.from, 'call:accepted');
      },
      0,
    ),
  );

  socket.on(
    'call:end',
    guarded('call:end', async () => {
      const ctx = await pairCtx(socket);
      const call = ctx && participantCall(ctx);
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
      const call = ctx && participantCall(ctx);
      if (!ctx || call?.state !== 'active') return;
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
      if (!ctx || participantCall(ctx)?.state !== 'active' || !parsed.success) return;
      emitToUser(ctx.partnerId, 'call:media', parsed.data);
    }),
  );

  socket.on(
    'call:hold',
    guarded('call:hold', async (raw: unknown) => {
      const held = holdSchema.safeParse(raw);
      if (!held.success || !signalLimiter.take(socket.id)) return;
      const ctx = await pairCtx(socket);
      const call = ctx && participantCall(ctx);
      const { callId, systemHold } = held.data;
      if (!ctx || !call || call.state !== 'active' || callId !== call.id) return;
      // The first snapshot is also this socket's opt-in. Legacy sockets
      // never join this room and retain the unchanged call:media protocol.
      await socket.join(holdRoom(ctx.userId));
      if (!socket.connected || participantCall(ctx) !== call) return;
      const previous = call.holdBy.get(ctx.userId) === true;
      call.holdBy.set(ctx.userId, systemHold);
      if (previous !== systemHold) {
        io.to(holdRoom(ctx.partnerId)).emit('call:hold', { callId, systemHold });
      }
      socket.emit('call:hold', {
        callId,
        systemHold: call.holdBy.get(ctx.partnerId) === true,
      });
    }),
  );

  socket.on('disconnecting', () => {
    const pairId = pairIdOf(socket);
    if (!pairId) return;
    const activeCall = calls.get(pairId);
    if (!activeCall || (activeCall.from !== userId && activeCall.to !== userId)) return;

    // A briefly offline callee may still open a push and answer during the
    // normal ring window. Only a vanished caller cancels an unanswered ring.
    if (activeCall.state === 'ringing' && activeCall.to === userId) return;
    const grace = activeCall.state === 'active' ? ACTIVE_DISCONNECT_GRACE_MS : RING_DISCONNECT_GRACE_MS;
    const key = `${pairId}:${userId}`;
    clearDisconnectTimer(pairId, userId);
    const t = setTimeout(() => {
      void io
        .in(userRoom(userId))
        .fetchSockets()
        .then((left) => {
          // A reconnect, a second disconnect, or a replacement call can race the
          // async room query; only this timer and this call may end the session.
          if (disconnectTimers.get(key) !== t) return;
          disconnectTimers.delete(key);
          if (calls.get(pairId) !== activeCall || left.length !== 0) return;
          endCall(pairId, activeCall.state === 'active' ? 'disconnected' : 'cancelled', userId);
        })
        .catch(() => {
          if (disconnectTimers.get(key) === t) disconnectTimers.delete(key);
        });
    }, grace);
    t.unref();
    disconnectTimers.set(key, t);
  });

  // Attach handlers first, then replay an unanswered invite only to the new
  // socket (including a cold app launch from a push notification).
  void socket.data.ready.then(() => {
    if (!socket.connected) return;
    const pairId = pairIdOf(socket);
    if (!pairId) return;
    clearDisconnectTimer(pairId, userId);
    const call = calls.get(pairId);
    if (call?.state === 'ringing' && call.to === userId) {
      socket.emit('call:incoming', incomingInvite(call));
    }
  }).catch(() => undefined);

  socket.on('disconnect', () => signalLimiter.drop(socket.id));
}
