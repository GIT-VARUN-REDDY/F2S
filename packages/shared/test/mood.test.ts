import assert from 'node:assert/strict';
import test from 'node:test';
import { EMOTIONAL_MOODS, MOODS, MOOD_BY_ID } from '../src/constants';
import { moodSchema } from '../src/schemas';

test('accepts emotional moods without invalidating existing app or saved IDs', () => {
  assert.ok(EMOTIONAL_MOODS.some(({ id }) => id === 'happy'));
  assert.ok(EMOTIONAL_MOODS.some(({ id }) => id === 'sad'));
  for (const mood of [...MOODS, ...EMOTIONAL_MOODS]) {
    assert.equal(moodSchema.parse({ mood: mood.id }).mood, mood.id);
    assert.equal(MOOD_BY_ID[mood.id], mood);
  }
  assert.deepEqual(moodSchema.parse({ mood: null }), { mood: null });
  for (const invalid of [{}, { mood: 'not-a-mood' }, { mood: 42 }]) {
    assert.equal(moodSchema.safeParse(invalid).success, false);
  }
});
