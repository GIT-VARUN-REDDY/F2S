import { z } from 'zod';
import { EMOJI_BURSTS, emojiSchema, parseYouTubeId, strokeSchema, type StrokeChunk, type WatchState, type PairLiveActivity } from '@f2s/shared';
import { randomToken } from '../lib/ids';
import { emitToPair, getIO, onPairEnded } from './bus';
import { pairCtx, pairIdOf, pairRoom, userRoom, type PairCtx, type PairzeeSocket } from './context';
import { createLimiter } from './limit';
import { fail, guarded, succeed } from './util';

/* ------------------------------------------------------------------ */
/* Emoji bursts                                                        */
/* ------------------------------------------------------------------ */

const emojiLimiter = createLimiter(4, 8);

/* ------------------------------------------------------------------ */
/* Whiteboard                                                          */
/* ------------------------------------------------------------------ */

const MAX_STROKES = 300;
const MAX_POINTS_PER_STROKE = 4_000;
const boards = new Map<string, StrokeChunk[]>();
const strokeLimiter = createLimiter(60, 120);

/* ------------------------------------------------------------------ */
/* Watch together                                                      */
/* ------------------------------------------------------------------ */

const watches = new Map<string, WatchState>();
const watchLimiter = createLimiter(5, 10);
const liveWatchLimiter = createLimiter(1, 5);
const liveDrawLimiter = createLimiter(1, 1);
const liveWatchSchema = z.object({
  pairId: z.string().min(1).max(80),
  videoId: z.string().regex(/^[A-Za-z0-9_-]{11}$/),
  active: z.boolean(),
}).strict();

const blankWatch = (): WatchState => ({
  videoId: null,
  playing: false,
  position: 0,
  updatedAt: Date.now(),
  by: null,
  serverTime: Date.now(),
});

const MAX_WATCH_POSITION = 60 * 60 * 24;

/** Position now, extrapolated from the last update while playing. */
const positionNow = (w: WatchState, now = Date.now()) =>
  Math.min(MAX_WATCH_POSITION, w.position + (w.playing ? Math.max(0, now - w.updatedAt) / 1000 : 0));

const watchLoadSchema = z.object({ videoId: z.string().max(2048).optional(), url: z.string().max(2048).optional() });
const positionSchema = z.object({
  videoId: z.string().regex(/^[A-Za-z0-9_-]{11}$/).optional(),
  position: z.number().min(0).max(MAX_WATCH_POSITION).optional(),
});

export function initShared() {
  onPairEnded((pairId) => {
    boards.delete(pairId);
    watches.delete(pairId);
  });
}

export function registerShared(socket: PairzeeSocket) {
  const source = randomToken(9);
  let liveWatchGeneration = 0;
  let liveWatch: { ctx: PairCtx; videoId: string } | undefined;
  const relay = (ctx: PairCtx, kind: PairLiveActivity['kind'], active: boolean) => {
    // Only the other account's sockets in this server-owned pair room receive it.
    getIO().to(pairRoom(ctx.pairId)).except(userRoom(ctx.userId))
      .emit('pair:live-activity', { pairId: ctx.pairId, from: ctx.userId, source, kind, active });
  };
  const endLiveWatch = () => {
    const previous = liveWatch;
    liveWatch = undefined;
    if (previous) relay(previous.ctx, 'watch', false);
  };

  socket.on('disconnect', () => {
    emojiLimiter.drop(socket.id);
    strokeLimiter.drop(socket.id);
    watchLimiter.drop(socket.id);
    liveDrawLimiter.drop(socket.id);
    liveWatchLimiter.drop(socket.id);
    endLiveWatch();
  });

  /* ---- emoji ---- */
  socket.on(
    'emoji:send',
    guarded('emoji:send', async (raw: unknown) => {
      if (!emojiLimiter.take(socket.id)) return;
      const ctx = await pairCtx(socket);
      const parsed = emojiSchema.safeParse(raw);
      if (!ctx || !parsed.success || !EMOJI_BURSTS.includes(parsed.data.emoji)) return;
      emitToPair(ctx.pairId, 'emoji:burst', { id: randomToken(6), emoji: parsed.data.emoji, from: ctx.userId });
    }),
  );

  /* ---- whiteboard ---- */
  socket.on(
    'board:sync',
    guarded(
      'board:sync',
      async (ack: unknown) => {
        const ctx = await pairCtx(socket);
        if (!ctx) return fail(ack, 'You need a pair');
        succeed(ack, boards.get(ctx.pairId) ?? []);
      },
      0,
    ),
  );

  socket.on(
    'board:stroke',
    guarded('board:stroke', async (raw: unknown) => {
      if (!strokeLimiter.take(socket.id)) return;
      const ctx = await pairCtx(socket);
      const parsed = strokeSchema.safeParse(raw);
      if (!ctx || !parsed.success) return;

      const chunk: StrokeChunk = { ...parsed.data, by: ctx.userId };
      const strokes = boards.get(ctx.pairId) ?? [];
      const existing = strokes.find((s) => s.id === chunk.id);
      if (existing) {
        if (existing.by !== ctx.userId) return; // can't extend someone else's stroke
        if (existing.points.length + chunk.points.length > MAX_POINTS_PER_STROKE) return;
        existing.points.push(...chunk.points);
        existing.done = chunk.done ?? existing.done;
      } else {
        strokes.push({ ...chunk });
        if (strokes.length > MAX_STROKES) strokes.shift();
      }
      boards.set(ctx.pairId, strokes);
      socket.to(pairRoom(ctx.pairId)).emit('board:stroke', chunk);
      if (socket.connected && pairIdOf(socket) === ctx.pairId && liveDrawLimiter.take(socket.id)) {
        relay(ctx, 'draw', true);
      }
    }),
  );

  socket.on(
    'board:undo',
    guarded('board:undo', async () => {
      const ctx = await pairCtx(socket);
      const strokes = ctx && boards.get(ctx.pairId);
      if (!ctx || !strokes) return;
      for (let i = strokes.length - 1; i >= 0; i--) {
        if (strokes[i]!.by === ctx.userId) {
          const [removed] = strokes.splice(i, 1);
          emitToPair(ctx.pairId, 'board:undo', { id: removed!.id });
          return;
        }
      }
    }),
  );

  socket.on(
    'board:clear',
    guarded('board:clear', async () => {
      const ctx = await pairCtx(socket);
      if (!ctx) return;
      boards.set(ctx.pairId, []);
      emitToPair(ctx.pairId, 'board:clear');
    }),
  );

  /* ---- watch together ---- */
  socket.on('watch:activity', guarded('watch:activity', async (raw: unknown) => {
    const parsed = liveWatchSchema.safeParse(raw);
    if (!parsed.success || !liveWatchLimiter.take(socket.id)) return;
    const { pairId, videoId, active } = parsed.data;
    const generation = ++liveWatchGeneration;
    // A stop can clear only activity reported by this socket.
    if (!active) {
      if (liveWatch?.ctx.pairId === pairId && liveWatch.videoId === videoId) endLiveWatch();
      return;
    }
    const ctx = await pairCtx(socket);
    if (generation !== liveWatchGeneration || !ctx || !socket.connected ||
      pairIdOf(socket) !== pairId || ctx.pairId !== pairId) return;
    const current = watches.get(ctx.pairId);
    if (!current?.playing || current.videoId !== videoId) return;
    if (liveWatch && (liveWatch.ctx.pairId !== pairId || liveWatch.videoId !== videoId)) endLiveWatch();
    liveWatch = { ctx, videoId };
    relay(ctx, 'watch', true);
  }));
  const publish = (pairId: string, w: WatchState) => {
    watches.set(pairId, w);
    const update = { ...w, serverTime: Date.now() };
    emitToPair(pairId, 'watch:state', update);
    return update;
  };

  const syncWatch = guarded('watch:sync', async (ack: unknown) => {
    const ctx = await pairCtx(socket);
    if (!ctx) return fail(ack, 'You need a pair');
    succeed(ack, { ...(watches.get(ctx.pairId) ?? blankWatch()), serverTime: Date.now() });
  }, 0);
  // Accept both the standard ack-only form and older Android's null payload.
  socket.on('watch:sync', (rawOrAck: unknown, ack?: unknown) =>
    syncWatch(typeof rawOrAck === 'function' ? rawOrAck : ack),
  );

  socket.on(
    'watch:load',
    guarded('watch:load', async (raw: unknown, ack?: unknown) => {
      if (!watchLimiter.take(socket.id)) return fail(ack, 'Please wait before using watch controls again.');
      const ctx = await pairCtx(socket);
      if (!ctx) return fail(ack, 'You need a pair');
      const parsed = watchLoadSchema.safeParse(raw);
      const id = parsed.success ? parseYouTubeId((parsed.data.videoId ?? parsed.data.url ?? '').trim()) : null;
      if (!id) return fail(ack, 'Enter a valid YouTube video link or ID.');
      const now = Date.now();
      const updatedAt = Math.max(now, (watches.get(ctx.pairId)?.updatedAt ?? 0) + 1);
      const next = publish(ctx.pairId, { videoId: id, playing: true, position: 0, updatedAt, by: ctx.userId, serverTime: now });
      succeed(ack, next);
    }, 1),
  );

  const transport = (event: 'watch:play' | 'watch:pause' | 'watch:seek') =>
    guarded(event, async (raw: unknown, ack?: unknown) => {
      if (!watchLimiter.take(socket.id)) return fail(ack, 'Please wait before using watch controls again.');
      const ctx = await pairCtx(socket);
      if (!ctx) return fail(ack, 'You need a pair');
      const parsed = positionSchema.safeParse(raw);
      if (!parsed.success || (event === 'watch:seek' && parsed.data.position === undefined)) {
        return fail(ack, 'Choose a valid playback position.');
      }
      const cur = watches.get(ctx.pairId);
      if (!cur?.videoId) return fail(ack, 'Load a video first.');
      if (parsed.data.videoId && parsed.data.videoId !== cur.videoId) {
        return fail(ack, 'Your pair switched videos. Try again on the current video.');
      }
      const now = Date.now();
      const playing = event === 'watch:play' ? true : event === 'watch:pause' ? false : cur.playing;
      const next = publish(ctx.pairId, {
        videoId: cur.videoId,
        playing,
        position: parsed.data.position ?? positionNow(cur, now),
        updatedAt: Math.max(now, cur.updatedAt + 1),
        by: ctx.userId,
        serverTime: now,
      });
      succeed(ack, next);
    }, 1);
  socket.on('watch:play', transport('watch:play'));
  socket.on('watch:pause', transport('watch:pause'));
  socket.on('watch:seek', transport('watch:seek'));
}

export { positionNow };
