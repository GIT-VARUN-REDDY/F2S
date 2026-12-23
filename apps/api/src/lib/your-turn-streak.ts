import { randomUUID } from 'node:crypto';

/** Matches the drawing TTL: today plus six prior UTC rounds can be recovered
 * from the original contribution documents. Keep one extra day in the recent
 * ledger so concurrent requests near midnight never compact a live round. */
export const YOUR_TURN_DAY_MS = 86_400_000;
export const YOUR_TURN_RETENTION_DAYS = 7;
const RECENT_DAYS = YOUR_TURN_RETENTION_DAYS + 1;

export type DailyTaskStreak = {
  currentDays: number;
  bestDays: number;
  completedToday: boolean;
};
export type StreakAnchor = {
  lastDay: number | null;
  run: number;
  best: number;
};
export type YourTurnStreakState = {
  revision: string;
  anchor: StreakAnchor;
  recentCompletedDays: number[];
};
const empty = (): StreakAnchor => ({ lastDay: null, run: 0, best: 0 });

export function utcDayNumber(date: Date) {
  return Math.floor(date.getTime() / YOUR_TURN_DAY_MS);
}
export function utcDayKey(day: number) {
  return new Date(day * YOUR_TURN_DAY_MS).toISOString().slice(0, 10);
}

/** The only facts retained for a completed day's streak are its UTC day
 * number. The anchor compacts old markers to three numbers, never artwork. */
function append(anchor: StreakAnchor, day: number): StreakAnchor {
  if (anchor.lastDay != null && day <= anchor.lastDay) return anchor;
  const run = anchor.lastDay === day - 1 ? anchor.run + 1 : 1;
  return { lastDay: day, run, best: Math.max(run, anchor.best) };
}

export function streakForDay(state: YourTurnStreakState | null | undefined, today: number): DailyTaskStreak {
  let summary = state?.anchor ?? empty();
  // A previous request can finish after a newer UTC-day request has committed.
  // Its response still represents its own round, not a future completion.
  for (const day of state?.recentCompletedDays ?? []) {
    if (day <= today) summary = append(summary, day);
  }
  return {
    currentDays: summary.lastDay === today || summary.lastDay === today - 1 ? summary.run : 0,
    bestDays: summary.best,
    completedToday: summary.lastDay === today,
  };
}

/** Pure, monotonic merge. A retry with the same completed-day IDs does not
 * alter a streak, neither does an uncompleted day. Late reconciliation of a
 * prior retained round can join two adjacent streaks before compaction.
 *
 * Returns null if no write is necessary. A compare-and-swap on revision is
 * used by the route to commit this result without dropping another device's
 * concurrent completion.
 */
export function mergeVerifiedCompletions(
  prior: YourTurnStreakState | null | undefined,
  verifiedDays: readonly number[],
  today: number,
): YourTurnStreakState | null {
  let anchor = prior?.anchor ?? empty();
  const recent = prior?.recentCompletedDays ?? [];
  const latest = Math.max(today, ...recent);
  const floor = latest - RECENT_DAYS + 1;
  const all = [...new Set([
    ...recent,
    ...verifiedDays.filter(day => Number.isSafeInteger(day) &&
      day <= today && day >= today - YOUR_TURN_RETENTION_DAYS + 1),
  ])].filter(day => anchor.lastDay == null || day > anchor.lastDay).sort((a, b) => a - b);
  const retained: number[] = [];
  for (const day of all) {
    if (day < floor) anchor = append(anchor, day);
    else retained.push(day);
  }
  if ((!prior || prior.anchor === anchor) &&
      recent.length === retained.length && recent.every((day, i) => day === retained[i])) return null;
  return { revision: randomUUID(), anchor, recentCompletedDays: retained };
}
