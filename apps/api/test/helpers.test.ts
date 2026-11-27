import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import { decodeCursor, encodeCursor } from '../src/lib/cursor';
import { turnCredentials } from '../src/lib/turn';
import { createLimiter } from '../src/realtime/limit';

const ID = '507f1f77bcf86cd799439011';

test('cursor round-trips a timestamp and object id', () => {
  const c = encodeCursor(new Date(1_700_000_000_000), ID);
  assert.deepEqual(decodeCursor(c), { t: 1_700_000_000_000, id: ID });
});

test('cursor decoding rejects anything we did not issue', () => {
  for (const bad of [undefined, '', 'not-base64!', Buffer.from('abc').toString('base64url'), Buffer.from(`12:zzz`).toString('base64url'), Buffer.from(`-5:${ID}`).toString('base64url')]) {
    assert.equal(decodeCursor(bad), null, String(bad));
  }
});

test('turn credentials follow the coturn REST scheme', () => {
  const now = 1_700_000_000_000;
  const { username, credential } = turnCredentials('s3cret', 'user1', 3600, now);
  assert.equal(username, `${1_700_000_000 + 3600}:user1`);
  assert.equal(credential, createHmac('sha1', 's3cret').update(username).digest('base64'));
});

test('limiter allows a burst, then throttles, then refills', () => {
  const l = createLimiter(2, 3);
  const t0 = 1_000_000;
  assert.deepEqual([l.take('a', t0), l.take('a', t0), l.take('a', t0), l.take('a', t0)], [true, true, true, false]);
  assert.equal(l.take('b', t0), true, 'keys are independent');
  assert.equal(l.take('a', t0 + 500), true, 'one token refilled after 500ms at 2/s');
  assert.equal(l.take('a', t0 + 500), false);
  l.drop('a');
  assert.equal(l.size, 1);
});
