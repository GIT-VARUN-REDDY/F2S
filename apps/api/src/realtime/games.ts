import { Types } from 'mongoose';
import { z } from 'zod';
import {
  GAME_META,
  PONG,
  battleshipEngine,
  checkersEngine,
  checkersLegalMoves,
  chessEngine,
  connect4Engine,
  createPong,
  dotsEngine,
  gameInviteSchema,
  isOver,
  mancalaEngine,
  redactBattleship,
  reversiEngine,
  reversiLegalMoves,
  setPongDir,
  stepPong,
  ticTacToeEngine,
  type BattleshipState,
  type CheckersState,
  type ReversiState,
  type Engine,
  type GameInviteDTO,
  type GameSnapshot,
  type GameStateMap,
  type GameType,
  type MessageDTO,
  type Outcome,
  type PlayerIdx,
  type PongState,
} from '@f2s/shared';
import { logger } from '../config/logger';
import { oid } from '../lib/ids';
import { postSystemMessage } from '../lib/messages';
import { notify } from '../lib/notify';
import { serializePair } from '../lib/pairing';
import { sendPush } from '../lib/push';
import { Pair } from '../models/Pair';
import { User } from '../models/User';
import { emitToPair, emitToUser, onPairEnded, type PairzeeServer } from './bus';
import { pairCtx, userRoom, type PairzeeSocket } from './context';
import { createLimiter } from './limit';
import { fail, guarded, succeed } from './util';

type AnyState = GameStateMap[GameType];

interface Session {
  type: GameType;
  players: [string, string];
  state: AnyState;
  startedAt: number;
  round: number;
  priorSeries: Series;
  status: 'playing' | 'over';
  recorded: boolean;
  timers: NodeJS.Timeout[];
  lastTick: number;
  missed: number;
}

type Series = NonNullable<GameSnapshot['series']>;

interface Invite extends GameInviteDTO {
  /** The person being invited. */
  to: string;
  messageId: string;
  messageDto: MessageDTO;
  timer: NodeJS.Timeout;
}

const INVITE_TTL_MS = 120_000;
const sessions = new Map<string, Session>();
const invites = new Map<string, Invite>();
const moveLimiter = createLimiter(10, 20);
const inputLimiter = createLimiter(60, 120);

const ENGINES = {
  tictactoe: ticTacToeEngine,
  connect4: connect4Engine,
  chess: chessEngine,
  reversi: reversiEngine,
  checkers: checkersEngine,
  dots: dotsEngine,
  mancala: mancalaEngine,
  battleship: battleshipEngine,
} as const;

const moveSchemas = {
  tictactoe: z.object({ cell: z.number().int().min(0).max(8) }),
  connect4: z.object({ col: z.number().int().min(0).max(6) }),
  chess: z.object({
    from: z.string().regex(/^[a-h][1-8]$/),
    to: z.string().regex(/^[a-h][1-8]$/),
    promotion: z.enum(['q', 'r', 'b', 'n']).optional(),
  }),
  reversi: z.object({ cell: z.number().int().min(0).max(63) }),
  checkers: z.object({ from: z.number().int().min(0).max(63), to: z.number().int().min(0).max(63) }),
  dots: z.object({ kind: z.enum(['h', 'v']), idx: z.number().int().min(0).max(19) }),
  mancala: z.object({ pit: z.number().int().min(0).max(12) }),
  battleship: z.object({ cell: z.number().int().min(0).max(48) }),
} as const;

function boardState(s: Session, viewerIdx: PlayerIdx) {
  switch (s.type) {
    case 'battleship':
      return redactBattleship(s.state as BattleshipState, viewerIdx);
    case 'reversi': {
      const state = s.state as ReversiState;
      return { ...state, legalCells: s.status === 'playing' ? reversiLegalMoves(state.board, state.turn) : [] };
    }
    case 'checkers': {
      const state = s.state as CheckersState;
      return { ...state, legalMoves: s.status === 'playing' ? checkersLegalMoves(state) : [] };
    }
    default:
      return s.state;
  }
}

function seriesScore(s: Session): Series {
  const wins: [number, number] = [...s.priorSeries.wins];
  let draws = s.priorSeries.draws;
  if (s.status === 'over') {
    const result = s.state as Outcome;
    if (result.draw) draws += 1;
    else if (result.winner !== null) wins[result.winner] += 1;
  }
  return { wins, draws };
}

const snapshotFor = (s: Session, viewerIdx: PlayerIdx): GameSnapshot =>
  ({
    type: s.type,
    players: s.players,
    startedAt: s.startedAt,
    round: s.round,
    series: seriesScore(s),
    status: s.status,
    state: boardState(s, viewerIdx),
  }) as GameSnapshot;

function broadcastState(pairId: string, s: Session) {
  if (s.type === 'battleship') {
    emitToUser(s.players[0], 'game:state', snapshotFor(s, 0));
    emitToUser(s.players[1], 'game:state', snapshotFor(s, 1));
  } else {
    emitToPair(pairId, 'game:state', snapshotFor(s, 0));
  }
}

function freshState(type: GameType): AnyState {
  return type === 'pong' ? createPong(0) : (ENGINES[type] as Engine<Outcome, unknown>).create(0) as AnyState;
}

function stopTimers(s: Session) {
  for (const t of s.timers) clearInterval(t);
  s.timers = [];
}

function closeSession(pairId: string, by: string | null, announce = true) {
  const s = sessions.get(pairId);
  if (!s) return;
  stopTimers(s);
  sessions.delete(pairId);
  if (announce) emitToPair(pairId, 'game:closed', { by });
}

function clearInvite(pairId: string): Invite | undefined {
  const inv = invites.get(pairId);
  if (inv) clearTimeout(inv.timer);
  invites.delete(pairId);
  return inv;
}

async function recordResult(pairId: string, s: Session) {
  if (s.recorded) return;
  s.recorded = true;
  const out = s.state as Outcome;
  const winnerId = out.winner === null ? null : s.players[out.winner];

  const pair = await Pair.findById(pairId);
  if (!pair) return;
  pair.stats.games += 1;
  if (winnerId) {
    const wins = (pair.stats.wins ?? {}) as Record<string, number>;
    wins[winnerId] = (wins[winnerId] ?? 0) + 1;
    pair.stats.wins = wins;
    pair.markModified('stats.wins');
    if (pair.stats.streak.userId && String(pair.stats.streak.userId) === winnerId) pair.stats.streak.count += 1;
    else {
      pair.stats.streak.userId = oid(winnerId);
      pair.stats.streak.count = 1;
    }
  }
  await pair.save();

  for (const m of pair.members) {
    const dto = await serializePair(pair.toObject(), String(m));
    emitToUser(String(m), 'pair:stats', dto.stats);
  }

  const people = await User.find({ _id: { $in: s.players } }).select('name').lean();
  const nameOf = (id: string) => people.find((p) => String(p._id) === id)?.name ?? 'Someone';
  const label = GAME_META[s.type].label;
  await postSystemMessage(pairId, winnerId ? `${nameOf(winnerId)} won ${label}` : `${label} ended in a draw`);
}

/** Pushes the new state to both players and, if the game just ended, books the result once. */
function settle(pairId: string, s: Session) {
  if (isOver(s.state as Outcome) || (s.type === 'pong' && (s.state as PongState).phase === 'over')) {
    s.status = 'over';
    stopTimers(s);
  }
  broadcastState(pairId, s);
  if (s.status === 'over') void recordResult(pairId, s).catch((err) => logger.error({ err }, 'recording game result failed'));
}

function startPong(io: PairzeeServer, pairId: string, s: Session) {
  s.lastTick = Date.now();
  s.timers.push(
    setInterval(() => {
      const now = Date.now();
      const dt = now - s.lastTick;
      s.lastTick = now;
      stepPong(s.state as PongState, dt);
      settle(pairId, s);
    }, Math.round(1000 / PONG.TICK_HZ)),
    // If someone closes the tab mid-rally, don't leave the ball flying forever.
    setInterval(() => {
      void Promise.all(s.players.map((id) => io.in(userRoom(id)).fetchSockets().then((x) => x.length > 0))).then((up) => {
        s.missed = up.every(Boolean) ? 0 : s.missed + 1;
        if (s.missed >= 3) closeSession(pairId, null);
      });
    }, 5_000),
  );
}

function begin(io: PairzeeServer, pairId: string, type: GameType, players: [string, string], round: number,
  priorSeries: Series = { wins: [0, 0], draws: 0 },
): Session {
  const s: Session = {
    type,
    players,
    state: freshState(type),
    startedAt: Date.now(),
    round,
    priorSeries,
    status: 'playing',
    recorded: false,
    timers: [],
    lastTick: Date.now(),
    missed: 0,
  };
  sessions.set(pairId, s);
  if (type === 'pong') startPong(io, pairId, s);
  broadcastState(pairId, s);
  return s;
}

async function resolveInvite(io: PairzeeServer, pairId: string, accepted: boolean) {
  const inv = clearInvite(pairId);
  if (!inv) return;
  const updated: MessageDTO = {
    ...inv.messageDto,
    game: { type: inv.game, status: accepted ? 'accepted' : 'declined' },
  };
  emitToPair(pairId, 'chat:message:update', updated);
  emitToPair(pairId, 'game:invite:resolved', { accepted });
  if (accepted) {
    const order: [string, string] = Math.random() < 0.5 ? [inv.by, inv.to] : [inv.to, inv.by];
    begin(io, pairId, inv.game, order, 1);
  }
}

export function initGames() {
  onPairEnded((pairId) => {
    closeSession(pairId, null, false);
    clearInvite(pairId);
  });
}

export function registerGames(io: PairzeeServer, socket: PairzeeSocket) {
  socket.on('disconnect', () => {
    moveLimiter.drop(socket.id);
    inputLimiter.drop(socket.id);
  });

  socket.on(
    'game:sync',
    guarded(
      'game:sync',
      async (ack: unknown) => {
        const ctx = await pairCtx(socket);
        if (!ctx) return fail(ack, 'You need a pair to play');
        const s = sessions.get(ctx.pairId);
        const inv = invites.get(ctx.pairId);
        const idx = s ? (s.players.indexOf(ctx.userId) as -1 | PlayerIdx) : -1;
        succeed(ack, {
          session: s ? snapshotFor(s, idx === 1 ? 1 : 0) : null,
          invite: inv ? { game: inv.game, by: inv.by, at: inv.at, inviteId: inv.messageId } : null,
        });
      },
      0,
    ),
  );

  socket.on(
    'game:invite',
    guarded(
      'game:invite',
      async (raw: unknown, ack: unknown) => {
        const ctx = await pairCtx(socket);
        if (!ctx) return fail(ack, 'You need a pair to play');
        const parsed = gameInviteSchema.safeParse(raw);
        if (!parsed.success) return fail(ack, 'Unknown game');
        const existing = sessions.get(ctx.pairId);
        if (existing?.status === 'playing') return fail(ack, 'Finish or quit the current game first');
        if (invites.has(ctx.pairId)) return fail(ack, 'There is already an open invite');
        if (existing) closeSession(ctx.pairId, ctx.userId, false);

        const game = parsed.data.game;
        const at = Date.now();
        const messageId = new Types.ObjectId().toString();
        const messageDto: MessageDTO = {
          id: messageId,
          pairId: ctx.pairId,
          senderId: ctx.userId,
          kind: 'game_invite',
          text: '',
          createdAt: new Date(at).toISOString(),
          readAt: null,
          game: { type: game, status: 'pending' },
        };
        const timer = setTimeout(() => void resolveInvite(io, ctx.pairId, false).catch(() => undefined), INVITE_TTL_MS);
        timer.unref();
        invites.set(ctx.pairId, { game, by: ctx.userId, to: ctx.partnerId, at, messageId, messageDto, timer });

        emitToPair(ctx.pairId, 'chat:message', messageDto);
        emitToUser(ctx.partnerId, 'game:invite', { game, by: ctx.userId, at, inviteId: messageId });
        const inviteData = {
          game, by: ctx.userId, pairId: ctx.pairId, inviteId: messageId, expiresAt: at + INVITE_TTL_MS,
        };
        void notify(ctx.partnerId, 'game_invite', { actorId: ctx.userId, data: inviteData });
        succeed(ack);
        void sendPush(ctx.partnerId, {
          title: 'New Pairzee game invite',
          body: 'Open Pairzee to join the match.',
          url: '/pair',
          tag: `game:${messageId}`,
          eventId: messageId,
          channelId: 'games',
          expiresAt: at + INVITE_TTL_MS,
          data: { type: 'game_invite', game, pairId: ctx.pairId, inviteId: messageId },
        }, () => invites.get(ctx.pairId)?.messageId === messageId,
        { webOnlyIfOffline: true }).catch(() => logger.warn('Game invite push dispatch failed'));
      },
      1,
    ),
  );

  socket.on(
    'game:respond',
    guarded(
      'game:respond',
      async (raw: { accept?: unknown; inviteId?: unknown }, ack: unknown) => {
        const ctx = await pairCtx(socket);
        if (!ctx) return fail(ack, 'You need a pair to play');
        const inv = invites.get(ctx.pairId);
        if (!inv || (raw?.inviteId != null && raw.inviteId !== inv.messageId)) {
          return fail(ack, 'That invite is no longer available');
        }
        const accept = raw?.accept === true;
        // Only the invited person can accept; either person can decline or withdraw.
        if (accept && inv.by === ctx.userId) return fail(ack, "You can't accept your own invite");
        await resolveInvite(io, ctx.pairId, accept);
        succeed(ack);
      },
      1,
    ),
  );

  socket.on(
    'game:move',
    guarded(
      'game:move',
      async (raw: { move?: unknown }, ack: unknown) => {
        const ctx = await pairCtx(socket);
        if (!ctx) return fail(ack, 'You need a pair to play');
        if (!moveLimiter.take(socket.id)) return fail(ack, 'Slow down a little');
        const s = sessions.get(ctx.pairId);
        if (!s || s.status !== 'playing') return fail(ack, 'There is no game in progress');
        if (s.type === 'pong') return fail(ack, 'Pong uses live input');

        const idx = s.players.indexOf(ctx.userId) as -1 | PlayerIdx;
        if (idx === -1) return fail(ack, 'You are not in this game');

        const move = moveSchemas[s.type].safeParse(raw?.move);
        if (!move.success) return fail(ack, 'Invalid move');

        const result = (ENGINES[s.type] as Engine<Outcome, unknown>).apply(s.state as Outcome, idx, move.data);
        if (!result.ok) return fail(ack, result.error);

        s.state = result.state as AnyState;
        settle(ctx.pairId, s);
        succeed(ack);
      },
      1,
    ),
  );

  socket.on(
    'pong:input',
    guarded('pong:input', async (raw: { dir?: unknown }) => {
      if (!inputLimiter.take(socket.id)) return;
      const ctx = await pairCtx(socket);
      const s = ctx && sessions.get(ctx.pairId);
      if (!ctx || !s || s.type !== 'pong' || s.status !== 'playing') return;
      const idx = s.players.indexOf(ctx.userId);
      if (idx === -1 || typeof raw?.dir !== 'number') return;
      setPongDir(s.state as PongState, idx as PlayerIdx, raw.dir);
    }),
  );

  /** One tap, no consent needed: swaps sides (who moves first, who is white) and starts again. */
  socket.on(
    'game:rematch',
    guarded(
      'game:rematch',
      async (ack: unknown) => {
        const ctx = await pairCtx(socket);
        const s = ctx && sessions.get(ctx.pairId);
        if (!ctx || !s) return fail(ack, 'There is no game to replay');
        if (s.status !== 'over') return fail(ack, 'The game is still going');
        stopTimers(s);
        const { wins, draws } = seriesScore(s);
        begin(io, ctx.pairId, s.type, [s.players[1], s.players[0]], s.round + 1,
          { wins: [wins[1], wins[0]], draws });
        succeed(ack);
      },
      0,
    ),
  );

  socket.on(
    'game:quit',
    guarded('game:quit', async () => {
      const ctx = await pairCtx(socket);
      if (ctx) closeSession(ctx.pairId, ctx.userId);
    }),
  );
}
