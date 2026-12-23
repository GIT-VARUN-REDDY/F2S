import { Pair } from '../models/Pair';
import { AppError, conflict } from './errors';
import type { YourTurnScope } from './your-turn';
import { mergeVerifiedCompletions, streakForDay } from './your-turn-streak';

const storageUnavailable = () => new AppError(
  503, 'YOUR_TURN_UNAVAILABLE', 'Your Turn is temporarily unavailable. Try again soon.',
);

/** An active-pair predicate is used on BOTH the read and every CAS write.
 * Unlike the artwork collection, aggregate streaks live on the existing Pair
 * document, survive drawing expiration and inherit ended-pair retention.
 */
export async function reconcileYourTurnStreak(scope: YourTurnScope, today: number, completedDays: readonly number[]) {
  const filter = {
    _id: scope.pairId, status: 'active' as const, members: { $all: [scope.memberId, scope.partnerId], $size: 2 },
  };
  for (let i = 0; i < 12; i++) {
    const pair = await Pair.findOne(filter).select('yourTurnStreak').lean().catch(() => {
      throw storageUnavailable();
    });
    if (!pair) throw conflict('This pair is no longer active', 'PAIR_ENDED');
    const prior = pair.yourTurnStreak;
    const next = mergeVerifiedCompletions(prior, completedDays, today);
    if (!next) return streakForDay(prior, today);

    const revision = prior
      ? { 'yourTurnStreak.revision': prior.revision }
      : { yourTurnStreak: null }; // Mongo null also matches an absent field.
    const result = await Pair.updateOne({ ...filter, ...revision }, { $set: { yourTurnStreak: next } },
      { timestamps: false, runValidators: true }).catch(() => { throw storageUnavailable(); });
    if (result.modifiedCount === 1) return streakForDay(next, today);
    // Another user/device/process wrote a newer revision. Read it and merge
    // the same verified facts, never increment a raw counter.
  }
  throw storageUnavailable();
}
