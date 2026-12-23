import { Router, type Request } from 'express';
import mongoose from 'mongoose';
import { AppError, asyncHandler, conflict } from '../lib/errors';
import {
  assertYourTurnRound,
  yourTurnContributionId,
  yourTurnResponse,
  yourTurnRound,
  yourTurnSubmissionSchema,
  type YourTurnDrawing,
  type YourTurnScope,
  type YourTurnSubmission,
} from '../lib/your-turn';
import { requireAuth, requirePaired } from '../middleware/auth';
import { validate } from '../middleware/validate';
import { utcDayKey, utcDayNumber, YOUR_TURN_RETENTION_DAYS } from '../lib/your-turn-streak';
import { reconcileYourTurnStreak } from '../lib/your-turn-streak-storage';
import { Pair } from '../models/Pair';

interface Contribution {
  _id: string;
  drawing: YourTurnDrawing;
  expiresAt: Date;
}

export const YOUR_TURN_COLLECTION = 'your_turn_contributions';
const indexes = new WeakMap<mongoose.mongo.Db, Promise<string>>();

const storageUnavailable = () => new AppError(
  503, 'YOUR_TURN_UNAVAILABLE', 'Your Turn is temporarily unavailable. Try again soon.',
);

// Native collection is opened lazily, so an off-by-default feature creates no
// model or indexes at server startup. The built-in _id index protects retries.
function collection() {
  const db = mongoose.connection.db;
  if (!db) throw storageUnavailable();
  return { db, contributions: db.collection<Contribution>(YOUR_TURN_COLLECTION) };
}

async function requireTTLIndex() {
  const { db, contributions } = collection();
  let pending = indexes.get(db);
  if (!pending) {
    pending = contributions.createIndex({ expiresAt: 1 }, { expireAfterSeconds: 0 }).catch(() => {
      indexes.delete(db);
      // Fail closed rather than store private drawings without retention, and
      // never pass a Mongo operation (may contain a drawing) into API logs.
      throw storageUnavailable();
    });
    indexes.set(db, pending);
  }
  await pending;
  return contributions;
}

async function currentScope(req: Request): Promise<YourTurnScope> {
  const user = req.user!;
  const memberId = String(user._id);
  const pair = await Pair.findOne({ _id: user.pairId, status: 'active', members: user._id })
    .select('_id members').lean();
  const partnerId = pair?.members.map(String).find((id) => id !== memberId);
  if (!pair || pair.members.length !== 2 || !partnerId) {
    throw conflict('This pair is no longer active', 'PAIR_ENDED');
  }
  return { pairId: String(pair._id), memberId, partnerId };
}

async function readRound(req: Request, scope: YourTurnScope, now: Date, round: ReturnType<typeof yourTurnRound>) {
  const { contributions } = collection();
  const keys = [scope.memberId, scope.partnerId].map((member) =>
    yourTurnContributionId(scope.pairId, round.day, member));
  const readToday = () => contributions.find(
    { _id: { $in: keys }, expiresAt: { $gt: now } },
    { projection: { _id: 1, drawing: 1 } },
  ).toArray().catch(() => { throw storageUnavailable(); });
  const today = utcDayNumber(now);
  // Recover only actually completed rounds still retained within the old TTL.
  // The candidate IDs hit Mongo's unique _id index; past artwork is never read.
  const previousDays = Array.from({ length: YOUR_TURN_RETENTION_DAYS - 1 }, (_, i) => today - i - 1);
  const historicalKeys = previousDays.map(day => [scope.memberId, scope.partnerId].map(member =>
    yourTurnContributionId(scope.pairId, utcDayKey(day), member)));
  let [rows, history] = await Promise.all([
    readToday(),
    contributions.find({ _id: { $in: historicalKeys.flat() }, expiresAt: { $gt: now } },
      { projection: { _id: 1 } }).toArray().catch(() => { throw storageUnavailable(); }),
  ]);
  const found = new Set(history.map(row => row._id));
  const completed = previousDays.filter((_day, i) => historicalKeys[i]!.every(key => found.has(key)));
  if (keys.every(key => rows.some(row => row._id === key))) completed.push(today);
  const streak = await reconcileYourTurnStreak(scope, today, completed);
  // A concurrent second submission may have committed a completion after our
  // first drawing snapshot. Do not show a completed badge on an unrevealed
  // view when the two halves are now available.
  if (streak.completedToday && rows.length < 2) rows = await readToday();

  // Check again after reading private payloads and saving aggregate progress.
  // Concurrent unpair operations cannot expose the previous pair's content.
  const current = await currentScope(req);
  if (current.pairId !== scope.pairId || current.partnerId !== scope.partnerId) {
    throw conflict('This pair is no longer active', 'PAIR_ENDED');
  }
  return yourTurnResponse(scope, round, new Map(rows.map(({ _id, drawing }) => [_id, drawing])), streak);
}

export const yourTurnRouter = Router();
yourTurnRouter.use(requireAuth, requirePaired);
yourTurnRouter.use((_req, res, next) => {
  res.set('Cache-Control', 'private, no-store');
  next();
});

yourTurnRouter.get('/', asyncHandler(async (req, res) => {
  const scope = await currentScope(req);
  const now = new Date();
  res.json({ data: await readRound(req, scope, now, yourTurnRound(now)) });
}));

yourTurnRouter.post('/contribution', validate(yourTurnSubmissionSchema), asyncHandler(async (req, res) => {
  const scope = await currentScope(req);
  const input = req.body as YourTurnSubmission;
  assertYourTurnRound(scope, yourTurnRound(new Date()).day, input);
  const saved = await requireTTLIndex();
  // Index creation can occupy the first request for a while; re-check the
  // pair and round rather than accepting a now-stale draft.
  const current = await currentScope(req);
  const now = new Date();
  const round = yourTurnRound(now);
  assertYourTurnRound(current, round.day, input);
  const _id = yourTurnContributionId(current.pairId, round.day, current.memberId);
  let inserted = false;
  try {
    await saved.insertOne({ _id, drawing: input.drawing, expiresAt: round.expiresAt });
    inserted = true;
  } catch (err) {
    if ((err as { code?: number } | null)?.code !== 11000) throw storageUnavailable();
    // A repeat request never overwrites the first drawing, even when two
    // requests for this member land concurrently.
  }
  try {
    res.json({ data: await readRound(req, current, now, round) });
  } catch (err) {
    if (inserted && err instanceof AppError && err.code === 'PAIR_ENDED') {
      await saved.deleteOne({ _id }).catch(() => undefined);
    }
    throw err;
  }
}));
