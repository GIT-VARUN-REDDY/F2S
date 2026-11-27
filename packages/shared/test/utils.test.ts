import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  ageFromDob,
  compatibilityScore,
  dobBoundsForAges,
  hash32,
  haversineKm,
  isAdultDob,
  parseYouTubeId,
} from '../src/utils';

const NOW = new Date('2026-11-24T12:00:00Z');

test('ageFromDob handles birthdays before/after today', () => {
  assert.equal(ageFromDob('2000-11-24', NOW), 26);
  assert.equal(ageFromDob('2000-11-25', NOW), 25);
  assert.equal(ageFromDob('2000-01-01', NOW), 26);
  assert.equal(ageFromDob('2008-11-25', NOW), 17);
});

test('isAdultDob enforces 18+', () => {
  assert.equal(isAdultDob('2008-11-24', NOW), true);
  assert.equal(isAdultDob('2008-11-25', NOW), false);
  assert.equal(isAdultDob('not-a-date', NOW), false);
});

test('dobBoundsForAges includes the exact age range and nothing else', () => {
  const { gte, lte } = dobBoundsForAges(25, 30, NOW);
  const within = (dob: string) => {
    const d = new Date(dob);
    return d >= gte && d <= lte;
  };
  assert.equal(within('2001-11-24'), true, 'turns 25 today');
  assert.equal(within('2001-11-25'), false, 'turns 25 tomorrow => still 24');
  assert.equal(within('1996-11-25'), true, 'turns 30 tomorrow => 29 today');
  assert.equal(within('1996-11-24'), true, 'is 30 today');
  assert.equal(within('1995-11-25'), true, 'turns 31 tomorrow => 30 today');
  assert.equal(within('1995-11-24'), false, '31 today');
});

test('bounds agree with ageFromDob over a sweep of dates', () => {
  for (const [lo, hi] of [[18, 25], [30, 30], [40, 80]] as const) {
    const { gte, lte } = dobBoundsForAges(lo, hi, NOW);
    for (let y = 1930; y <= 2008; y++) {
      for (const md of ['01-01', '06-15', '11-23', '11-24', '11-25', '12-31']) {
        const dob = `${y}-${md}`;
        const d = new Date(dob);
        const age = ageFromDob(dob, NOW);
        assert.equal(d >= gte && d <= lte, age >= lo && age <= hi, `${dob} age ${age} in [${lo},${hi}]`);
      }
    }
  }
});

test('haversineKm: Delhi → Mumbai ≈ 1150 km', () => {
  const km = haversineKm([77.209, 28.6139], [72.8777, 19.076]);
  assert.ok(km > 1100 && km < 1200, String(km));
  assert.equal(Math.round(haversineKm([0, 0], [0, 0])), 0);
});

test('compatibilityScore rewards shared interests and is symmetric', () => {
  const a = { interests: ['gaming', 'music', 'coffee', 'travel'], dob: '1998-05-05', coords: [77.2, 28.6] as [number, number] };
  const same = { ...a };
  const none = { interests: ['yoga', 'baking', 'plants'], dob: '1998-05-05', coords: [77.2, 28.6] as [number, number] };
  const high = compatibilityScore(a, same, NOW);
  const low = compatibilityScore(a, none, NOW);
  assert.ok(high > low, `${high} > ${low}`);
  assert.equal(high, 100);
  assert.equal(compatibilityScore(a, none, NOW), compatibilityScore(none, a, NOW));
  assert.ok(low >= 0 && low <= 100);
});

test('compatibilityScore tolerates missing location and dob', () => {
  const s = compatibilityScore({ interests: ['a'], dob: null }, { interests: ['a'], dob: undefined }, NOW);
  assert.ok(s > 70 && s <= 100, String(s));
});

test('parseYouTubeId accepts common URL shapes', () => {
  const id = 'dQw4w9WgXcQ';
  assert.equal(parseYouTubeId(`https://www.youtube.com/watch?v=${id}&t=10s`), id);
  assert.equal(parseYouTubeId(`https://youtu.be/${id}?si=abc`), id);
  assert.equal(parseYouTubeId(`https://m.youtube.com/shorts/${id}`), id);
  assert.equal(parseYouTubeId(`https://www.youtube.com/embed/${id}`), id);
  assert.equal(parseYouTubeId(id), id);
  assert.equal(parseYouTubeId('https://evil.example/watch?v=' + id), null);
  assert.equal(parseYouTubeId('hello'), null);
});

test('parseYouTubeId accepts links pasted without a scheme and rejects other protocols', () => {
  const id = 'dQw4w9WgXcQ';
  assert.equal(parseYouTubeId(`youtu.be/${id}`), id);
  assert.equal(parseYouTubeId(`www.youtube.com/watch?v=${id}`), id);
  assert.equal(parseYouTubeId(`  m.youtube.com/shorts/${id}  `), id);
  assert.equal(parseYouTubeId(`javascript://youtube.com/watch?v=${id}`), null);
  assert.equal(parseYouTubeId(`ftp://youtu.be/${id}`), null);
  assert.equal(parseYouTubeId('not a link'), null);
});

test('hash32 is deterministic and spreads', () => {
  assert.equal(hash32('abc'), hash32('abc'));
  assert.notEqual(hash32('abc'), hash32('abd'));
});
