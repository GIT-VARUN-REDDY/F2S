import { test } from 'node:test';
import assert from 'node:assert/strict';
import { normalizeKey } from '../src/keys';

test('named keys and aliases normalise', () => {
  assert.equal(normalizeKey('Enter'), 'Enter');
  assert.equal(normalizeKey(' '), 'Space');
  assert.equal(normalizeKey('Esc'), 'Escape');
  assert.equal(normalizeKey('Left'), 'ArrowLeft');
  assert.equal(normalizeKey('F5'), 'F5');
});

test('single printable characters pass, including emoji', () => {
  for (const k of ['a', 'Z', '7', '!', 'é', '😀']) assert.equal(normalizeKey(k), k);
});

test('junk and unsupported keys are dropped', () => {
  for (const k of ['Dead', 'Unidentified', 'MediaPlayPause', '', 'x'.repeat(40), 5, null, undefined, {}]) {
    assert.equal(normalizeKey(k), null, String(k));
  }
});
