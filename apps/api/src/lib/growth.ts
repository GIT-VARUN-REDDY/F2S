import { createHmac, randomInt } from 'node:crypto';
import type { Types } from 'mongoose';
import { logger } from '../config/logger';
import { env } from '../config/env';
import { GrowthInvite, GrowthMilestone, GrowthRound } from '../models/Growth';
import { Pair } from '../models/Pair';
import { conflict } from './errors';

export const DAY_MS = 86_400_000;
const IST_OFFSET = 330 * 60_000;
const CODE_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
export const GROWTH_INVITE_PATTERN = /^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{8}$/;
const PROMPTS = [
  ['Rainy evening: what are you choosing?', 'Chai and a movie', 'A long drive'],
  ['What would you rather make together?', 'A terrible doodle', 'A surprisingly good playlist'],
  ['For a late-night snack, what comes first?', 'Something spicy', 'Something sweet'],
  ['Which game night sounds better?', 'A quick rematch', 'Learning a game together'],
  ['For an unexpected day off, what would you pick?', 'A lazy morning', 'An early adventure'],
  ['Which tiny surprise would you enjoy?', 'A funny note', 'A song picked for you'],
  ['Where would you pause for a break?', 'Somewhere quiet', 'Somewhere with a buzz'],
  ['What makes a better first challenge?', 'A word puzzle', 'A drawing challenge'],
  ['Pick a snack to split.', 'Crispy samosas', 'Warm brownies'],
  ['Which would you rather find?', 'An old arcade', 'A hidden library'],
  ['A free hour: what are you watching?', 'A comedy clip', 'A mystery short'],
  ['What is more fun to plan?', 'A road trip playlist', 'A midnight snack menu'],
  ['Pick a game strategy.', 'Think it through', 'Try the surprising move'],
  ['What would brighten an ordinary day?', 'A tiny adventure', 'A proper nap'],
] as const;

const dayLabel = (utcMs: number) => new Date(utcMs).toISOString().slice(0, 10);
export function growthCalendar(now: Date) {
  const local = now.getTime() + IST_OFFSET;
  const dayNumber = Math.floor(local / DAY_MS);
  const day = dayLabel(dayNumber * DAY_MS);
  const monday = dayLabel((dayNumber - ((new Date(local).getUTCDay() + 6) % 7)) * DAY_MS);
  const [prompt, ...choices] = PROMPTS[(dayNumber % PROMPTS.length + PROMPTS.length) % PROMPTS.length]!;
  return { day, monday, prompt, choices };
}

export const pilotSchedule = () => ({
  matchingStartsAt: env.GROWTH_MATCHING_STARTS_AT ?? null,
  matchingEndsAt: env.GROWTH_MATCHING_ENDS_AT ?? null,
});

const toPublicAnswer = (value: { choice: number; guess: number } | null | undefined) =>
  value ? { choice: value.choice, guess: value.guess } : null;

export async function activeGrowthPair(pairId: Types.ObjectId, viewer: Types.ObjectId) {
  return Pair.findOne({ _id: pairId, members: viewer, status: 'active' }).select('members createdAt').lean();
}

type PilotPair = NonNullable<Awaited<ReturnType<typeof activeGrowthPair>>>;
function sideOf(pair: PilotPair, viewer: Types.ObjectId) {
  return pair.members[0].equals(viewer) ? 'left' : 'right';
}

export async function growthState(now: Date, viewer: Types.ObjectId, pair: PilotPair | null) {
  const state = { enabled: true, pilot: pilotSchedule() };
  if (!pair) return state;
  const { day, monday, prompt, choices } = growthCalendar(now);
  const [row, weekCount] = await Promise.all([
    GrowthRound.findOne({ pair: pair._id, day }).lean(),
    GrowthRound.countDocuments({ pair: pair._id, day: { $gte: monday, $lte: day }, left: { $ne: null }, right: { $ne: null } }),
  ]);
  const side = sideOf(pair, viewer);
  const mine = toPublicAnswer(row?.[side]);
  const partner = toPublicAnswer(row?.[side === 'left' ? 'right' : 'left']);
  if (!(await activeGrowthPair(pair._id, viewer))) return state;
  return {
    ...state, weekCount,
    today: { id: day, prompt, choices, mine, partnerDone: partner !== null, reveal: mine ? partner : null },
  };
}

function duplicate(err: unknown): boolean {
  return typeof err === 'object' && err !== null && 'code' in err && err.code === 11000;
}

export async function submitGrowthAnswer(now: Date, viewer: Types.ObjectId, pair: PilotPair, input: {
  id: string; choice: number; guess: number;
}) {
  const { day } = growthCalendar(now);
  if (input.id !== day) throw conflict('Today’s challenge has changed. Refresh to see it.', 'GROWTH_DAY_CHANGED');
  const identity = { pair: pair._id, day };
  try {
    await GrowthRound.updateOne(identity, { $setOnInsert: { purgeAt: new Date(now.getTime() + 8 * DAY_MS) } }, { upsert: true });
  } catch (err) {
    if (!duplicate(err)) throw err; // The other member created today's row first.
  }
  const side = sideOf(pair, viewer);
  await GrowthRound.updateOne({ ...identity, [side]: null }, {
    $set: { [side]: { choice: input.choice, guess: input.guess, submittedAt: now } },
  });
  if (!(await activeGrowthPair(pair._id, viewer))) {
    await GrowthRound.deleteMany({ pair: pair._id });
    throw conflict('This pair is no longer active', 'NOT_PAIRED');
  }

  const answered = await GrowthRound.findOne(identity).lean();
  const firstWindowEnd = pair.createdAt.getTime() + DAY_MS;
  const activated = Boolean(answered?.left && answered?.right &&
    answered.left.submittedAt.getTime() < firstWindowEnd && answered.right.submittedAt.getTime() < firstWindowEnd);
  const submittedAt = answered?.[side]?.submittedAt.getTime();
  const day7 = submittedAt !== undefined && submittedAt >= pair.createdAt.getTime() + 7 * DAY_MS &&
    submittedAt < pair.createdAt.getTime() + 8 * DAY_MS;
  if (activated || day7) {
    const filter = { pair: pair._id };
    const update = {
      $set: { ...(activated ? { activated: true } : {}), ...(day7 ? { [side === 'left' ? 'day7Left' : 'day7Right']: true } : {}) },
    };
    try {
      // Pair creation seeds the invite-only denominator. Organic pairs can play without being counted.
      await GrowthMilestone.updateOne(filter, update);
    } catch {
      logger.warn('Pairzee growth milestone update failed');
    }
  }
  return growthState(now, viewer, pair);
}

export function growthCodeDigest(code: string) {
  return createHmac('sha256', env.JWT_ACCESS_SECRET).update(`pairzee:growth-invite:v1:${code}`).digest('hex');
}

export async function issueGrowthInvite(owner: Types.ObjectId, now: Date) {
  // A newly generated code revokes the previous unclaimed code. At most one is active per owner.
  await GrowthInvite.updateMany({ owner, active: true }, { $set: { active: false } });
  for (let n = 0; n < 3; n++) {
    const code = Array.from({ length: 8 }, () => CODE_ALPHABET[randomInt(CODE_ALPHABET.length)]).join('');
    try {
      await GrowthInvite.create({
        owner, digest: growthCodeDigest(code), issuedAt: now, active: true,
        expiresAt: new Date(now.getTime() + DAY_MS), purgeAt: new Date(now.getTime() + 31 * DAY_MS),
      });
      return code;
    } catch (err) {
      if (!duplicate(err)) throw err;
      if (await GrowthInvite.exists({ owner, active: true })) break;
    }
  }
  throw conflict('An invite was just created. Please try again.', 'GROWTH_INVITE_BUSY');
}

export async function recordGrowthPair(pair: Types.ObjectId, pairedAt: Date, request?: Types.ObjectId) {
  if (!env.GROWTH_PILOT_ENABLED || !request) return;
  try {
    await GrowthMilestone.updateOne({ pair }, { $setOnInsert: {
      pairedAt, purgeAt: new Date(pairedAt.getTime() + 31 * DAY_MS),
    } }, { upsert: true });
    await GrowthInvite.updateOne({ request }, { $set: { pairedAt } });
  } catch {
    // Pair creation should succeed even when pilot metrics cannot be recorded.
    logger.warn('Pairzee growth milestone write failed');
  }
}

export async function aggregateGrowthMetrics(now: Date) {
  const cutoff = new Date(now.getTime() - 30 * DAY_MS);
  const firstMature = new Date(now.getTime() - DAY_MS);
  const day7Mature = new Date(now.getTime() - 8 * DAY_MS);
  // Counts only; no member, pair, invite, prompt or answer identifiers are returned.
  const invites = { issuedAt: { $gte: cutoff, $lte: now } };
  const activationCohort = { pairedAt: { $gte: cutoff, $lte: firstMature } };
  const retentionCohort = { pairedAt: { $gte: cutoff, $lte: day7Mature } };
  // Both engagement cohorts include only pairs formed through a pilot invite.
  const [issued, redeemed, paired, firstCohort, day7Cohort, activated, bothDay7] = await Promise.all([
    GrowthInvite.countDocuments(invites),
    GrowthInvite.countDocuments({ ...invites, redeemedAt: { $exists: true } }),
    GrowthInvite.countDocuments({ ...invites, pairedAt: { $exists: true } }),
    GrowthMilestone.countDocuments(activationCohort),
    GrowthMilestone.countDocuments(retentionCohort),
    GrowthMilestone.countDocuments({ ...activationCohort, activated: true }),
    GrowthMilestone.countDocuments({ ...retentionCohort, day7Left: true, day7Right: true }),
  ]);
  return { cohort: 'invite-originated', activity: 'same-brain', windowDays: 30, issued, redeemed, paired,
    first24h: { eligiblePairs: firstCohort, bothCompleted: activated },
    day7: { eligiblePairs: day7Cohort, bothCompleted: bothDay7 } };
}
