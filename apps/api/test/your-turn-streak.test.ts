import assert from 'node:assert/strict';
import test from 'node:test';
import {
  mergeVerifiedCompletions, streakForDay, utcDayKey, utcDayNumber,
  type YourTurnStreakState,
} from '../src/lib/your-turn-streak';

const today = utcDayNumber(new Date('2026-12-23T00:00:00.000Z'));

test('shared streak is zero until a completed day, then survives the next open round only', () => {
  assert.deepEqual(streakForDay(null, today), { currentDays: 0, bestDays: 0, completedToday: false });
  assert.equal(mergeVerifiedCompletions(null, [], today), null);
  const one = mergeVerifiedCompletions(null, [today], today)!;
  assert.deepEqual(streakForDay(one, today), { currentDays: 1, bestDays: 1, completedToday: true });
  assert.equal(mergeVerifiedCompletions(one, [today, today], today), null);
  assert.deepEqual(streakForDay(one, today + 1), { currentDays: 1, bestDays: 1, completedToday: false });
  assert.deepEqual(streakForDay(one, today + 2), { currentDays: 0, bestDays: 1, completedToday: false });
  assert.equal(utcDayKey(today), '2026-12-23');
  assert.equal(utcDayNumber(new Date('2026-12-22T23:59:59.999Z')), today - 1);
});

test('only confirmed retained days count, missed days reset current not best', () => {
  const first = mergeVerifiedCompletions(null, [today - 7, today - 6, today - 5, today - 3, today - 1, today + 1, NaN], today)!;
  assert.deepEqual(first.recentCompletedDays, [today - 6, today - 5, today - 3, today - 1]);
  assert.deepEqual(streakForDay(first, today), { currentDays: 1, bestDays: 2, completedToday: false });
  const next = mergeVerifiedCompletions(first, [today], today)!;
  assert.deepEqual(streakForDay(next, today), { currentDays: 2, bestDays: 2, completedToday: true });
  const reset = mergeVerifiedCompletions(next, [today + 2], today + 2)!;
  assert.deepEqual(streakForDay(reset, today + 2), { currentDays: 1, bestDays: 2, completedToday: true });
});

test('late proof from a retained previous round joins streaks even after newer completion', () => {
  const newDay = mergeVerifiedCompletions(null, [today - 2, today], today)!;
  assert.equal(streakForDay(newDay, today).currentDays, 1);
  const recovered = mergeVerifiedCompletions(newDay, [today - 1], today)!;
  assert.deepEqual(streakForDay(recovered, today), { currentDays: 3, bestDays: 3, completedToday: true });
  assert.deepEqual(streakForDay(recovered, today - 1), { currentDays: 2, bestDays: 2, completedToday: true });
  assert.equal(mergeVerifiedCompletions(recovered, [today, today - 1], today), null);
});

test('hundred-day chain compacts to a bounded summary that survives all drawing TTL deletions', () => {
  let state: YourTurnStreakState | null = null;
  for (let i = 0; i < 100; i++) {
    state = mergeVerifiedCompletions(state, [today + i], today + i)!;
    assert.ok(state.recentCompletedDays.length <= 8);
    assert.equal(streakForDay(state, today + i).currentDays, i + 1);
  }
  const compacted = mergeVerifiedCompletions(state, [], today + 110)!;
  assert.deepEqual(compacted.recentCompletedDays, []);
  assert.deepEqual(compacted.anchor, { lastDay: today + 99, run: 100, best: 100 });
  assert.deepEqual(streakForDay(compacted, today + 110), { currentDays: 0, bestDays: 100, completedToday: false });
  const restarted = mergeVerifiedCompletions(compacted, [today + 110], today + 110)!;
  assert.deepEqual(streakForDay(restarted, today + 110), { currentDays: 1, bestDays: 100, completedToday: true });
});
