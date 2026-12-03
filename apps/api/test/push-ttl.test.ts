import assert from 'node:assert/strict';
import test from 'node:test';

test('push deadlines use remaining whole seconds and drop stale alerts', async () => {
  Object.assign(process.env, {
    MONGODB_URI: 'mongodb://127.0.0.1:27017/fixture',
    JWT_ACCESS_SECRET: 'test-access-'.padEnd(32, '0'),
    JWT_REFRESH_SECRET: 'test-refresh-'.padEnd(32, '0'),
    WORKER_SHARED_SECRET: 'test-worker-'.padEnd(32, '0'),
    CLOUDINARY_CLOUD_NAME: 'fixture',
    CLOUDINARY_API_KEY: 'fixture',
    CLOUDINARY_API_SECRET: 'fixture',
  });
  const { pushTtlSeconds } = await import('../src/lib/push');
  const now = 1_000_000;
  const ringEnds = now + 45_000;
  assert.equal(pushTtlSeconds(undefined, now), 3600);
  assert.equal(pushTtlSeconds(ringEnds, now), 45);
  assert.equal(pushTtlSeconds(ringEnds, now + 1_500), 43);
  assert.equal(pushTtlSeconds(ringEnds, ringEnds - 999), 0);
  assert.equal(pushTtlSeconds(ringEnds, ringEnds + 1000), 0);
});
