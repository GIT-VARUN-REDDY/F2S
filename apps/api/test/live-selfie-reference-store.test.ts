import assert from 'node:assert/strict';
import test from 'node:test';
import { createSelfieReferenceStore } from '../src/lib/live-selfie-reference-store';
import { createChallengeStore } from '../src/lib/live-selfie-challenges';

test('prepared reference is photo/account scoped and only usable once', () => {
  const refs = createSelfieReferenceStore();
  const cs = createChallengeStore();
  const data = new Float32Array([1, 2]);
  const id = refs.put('owner', 'photo', data)!;
  assert.equal(refs.has('other', id, 'photo'), false);
  assert.equal(refs.has('owner', id, 'replacement'), false);
  assert.equal(refs.has('owner', id, 'photo'), true);
  const challenge = cs.issue('owner', 'photo', 'digest', id)!;
  assert.equal(cs.consume('owner', challenge.id, 'photo')?.reference, id);
  assert.equal(refs.consume('owner', id, 'photo'), data);
  assert.equal(refs.consume('owner', id, 'photo'), undefined);
  data.fill(0);
});

test('expired, replaced and wrong-photo buffers are wiped', () => {
  let now = 0;
  const refs = createSelfieReferenceStore(() => now);
  const replaced = new Float32Array([7]);
  const expired = new Float32Array([6]);
  refs.put('owner', 'photo', replaced);
  const token = refs.put('owner', 'photo', expired)!;
  assert.deepEqual(Array.from(replaced), [0]);
  now = 151_000;
  assert.equal(refs.consume('owner', token, 'photo'), undefined);
  assert.deepEqual(Array.from(expired), [0]);
  const changed = new Float32Array([5]);
  const second = refs.put('owner', 'photo', changed)!;
  assert.equal(refs.consume('owner', second, 'different'), undefined);
  assert.deepEqual(Array.from(changed), [0]);
});
