import assert from 'node:assert/strict';
import test from 'node:test';

test('hangout writes atomically guard active membership, revision, expiry, and recipient', async (t) => {
  Object.assign(process.env, {
    NODE_ENV: 'test',
    LOG_LEVEL: 'silent',
    MONGODB_URI: 'mongodb://127.0.0.1:27017/pairzee_hangout_test',
    CLOUDINARY_CLOUD_NAME: 'test',
    CLOUDINARY_API_KEY: 'test',
    CLOUDINARY_API_SECRET: 'test',
    JWT_ACCESS_SECRET: 'test-access-secret-not-for-deploy-000',
    JWT_REFRESH_SECRET: 'test-refresh-secret-not-for-deploy-00',
    WORKER_SHARED_SECRET: 'test-worker-secret-not-for-deploy-000',
  });
  const { Pair } = await import('../src/models/Pair');
  const { acceptHangout, proposeHangout, hangoutProposal } = await import('../src/lib/hangout');
  const id = '000000000000000000000001';
  const member = '000000000000000000000002';
  const old = '000000000000000000000003';
  const now = new Date('2026-12-08T12:00:00Z');
  const later = '2026-12-08T13:00:00Z';
  const mock = t.mock.method(Pair, 'findOneAndUpdate', (..._args: unknown[]) => ({
    select: () => ({ lean: async () => null }),
  }));

  assert.equal(hangoutProposal.safeParse({ activity: 'movie', startsAt: later, expectedId: old }).success, false);
  await assert.rejects(proposeHangout(id, member, { activity: 'watch', startsAt: now.toISOString(), expectedId: null }, now),
    (error: { code: string }) => error.code === 'HANGOUT_TIME');
  assert.equal(mock.mock.callCount(), 0);
  await assert.rejects(proposeHangout(id, member, { activity: 'watch', startsAt: later, expectedId: old }, now),
    (error: { code: string }) => error.code === 'HANGOUT_CHANGED');
  await assert.rejects(acceptHangout(id, member, old, now),
    (error: { code: string }) => error.code === 'HANGOUT_CHANGED');
  const [propose, accept] = mock.mock.calls.map((call) => call.arguments[0] as Record<string, unknown>);
  for (const filter of [propose!, accept!]) {
    assert.equal(filter._id, id);
    assert.equal(filter.members, member);
    assert.equal(filter.status, 'active');
    assert.equal(String(filter['hangout.revision']), old);
    assert.deepEqual(filter['hangout.startsAt'], { $gt: now });
  }
  assert.equal(accept!['hangout.status'], 'pending');
  assert.equal(String((accept!['hangout.proposedBy'] as { $ne: unknown }).$ne), member);
  const update = mock.mock.calls[1]!.arguments[1] as { $set: Record<string, unknown> };
  assert.equal(update.$set['hangout.status'], 'accepted');
  assert.notEqual(String(update.$set['hangout.revision']), old);
});
