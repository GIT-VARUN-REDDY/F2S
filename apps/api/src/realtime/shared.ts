import { z } from 'zod';
import { EMOJI_BURSTS, emojiSchema, parseYouTubeId, strokeSchema, type StrokeChunk, type WatchState } from '@f2s/shared';
import { randomToken } from '../lib/ids';
import { emitToPair, onPairEnded } from './bus';
import { pairCtx, pairRoom, type PairzeeSocket } from './context';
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

const blankWatch = (): WatchState => ({
  videoId: null,
  playing: false,
  position: 0,
  updatedAt: Date.now(),
  by: null,
  serverTime: Date.now(),
});

/** Position now, extrapolated from the last update while playing. */
const positionNow = (w: WatchState) => (w.playing ? w.position + (Date.now() - w.updatedAt) / 1000 : w.position);

const positionSchema = z.object({ position: z.number().min(0).max(60 * 60 * 24) });

export function initShared() {
  onPairEnded((pairId) => {
    boards.delete(pairId);
    watches.delete(pairId);
  });
}

export function registerShared(socket: PairzeeSocket) {
  socket.on('disconnect', () => {
    emojiLimiter.drop(socket.id);
    strokeLimiter.drop(socket.id);
    watchLimiter.drop(socket.id);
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
  const publish = (pairId: string, w: WatchState) => {
    watches.set(pairId, w);
    emitToPair(pairId, 'watch:state', { ...w, serverTime: Date.now() });
  };

  socket.on(
    'watch:sync',
    guarded(
      'watch:sync',
      async (ack: unknown) => {
        const ctx = await pairCtx(socket);
        if (!ctx) return fail(ack, 'You need a pair');
        succeed(ack, { ...(watches.get(ctx.pairId) ?? blankWatch()), serverTime: Date.now() });
      },
      0,
    ),
  );

  socket.on(
    'watch:load',
    guarded('watch:load', async (raw: { videoId?: unknown }) => {
      if (!watchLimiter.take(socket.id)) return;
      const ctx = await pairCtx(socket);
      const id = typeof raw?.videoId === 'string' ? parseYouTubeId(raw.videoId) : null;
      if (!ctx || !id) return;
      publish(ctx.pairId, { videoId: id, playing: true, position: 0, updatedAt: Date.now(), by: ctx.userId, serverTime: Date.now() });
    }),
  );

  const transport = (event: 'watch:play' | 'watch:pause' | 'watch:seek') =>
    guarded(event, async (raw: unknown) => {
      if (!watchLimiter.take(socket.id)) return;
      const ctx = await pairCtx(socket);
      const parsed = positionSchema.safeParse(raw);
      const cur = ctx && watches.get(ctx.pairId);
      if (!ctx || !cur?.videoId || !parsed.success) return;
      const playing = event === 'watch:play' ? true : event === 'watch:pause' ? false : cur.playing;
      publish(ctx.pairId, {
        videoId: cur.videoId,
        playing,
        position: parsed.data.position,
        updatedAt: Date.now(),
        by: ctx.userId,
        serverTime: Date.now(),
      });
    });
  socket.on('watch:play', transport('watch:play'));
  socket.on('watch:pause', transport('watch:pause'));
  socket.on('watch:seek', transport('watch:seek'));
}

export { positionNow };
