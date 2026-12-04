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

test('native notification carries a stable identifier, bounds its lifetime and conceals social text', async () => {
  const { nativePushMessage, fcmDeviceUnregistered } = await import('../src/lib/push');
  const now = 1_000_000;
  const base = { title: 'User name', body: 'Private text', url: '/discover', eventId: 'event', tag: 'event' };
  const msg = nativePushMessage('intended-user', 'fake-device', {
    ...base, channelId: 'pair_requests', expiresAt: now + 25_000,
    data: { type: 'pair_request', recipientId: 'must-not-override' },
  }, now);
  assert.deepEqual(msg?.notification, {title: 'New Pairzee activity', body: 'Open Pairzee to view your notification.'});
  assert.equal(msg?.data.recipientId, 'intended-user');
  assert.equal(msg?.data.eventId, 'event');
  assert.equal((msg?.data as Record<string, string> | undefined)?.type, 'pair_request');
  assert.equal(msg?.android.ttl, '25s');
  assert.equal(msg?.android.notification.visibility, 'PRIVATE');
  assert.equal(nativePushMessage('intended-user', 'fake-device', {...base, expiresAt: now - 1}, now), null);
  assert.equal(nativePushMessage('intended-user', 'fake-device', {
    ...base, channelId: 'messages', expiresAt: now + 86_400_000,
  }, now)?.android.ttl, '86400s');
  assert.equal(fcmDeviceUnregistered({error:{status:'NOT_FOUND'}}), false);
  assert.equal(fcmDeviceUnregistered({error:{status:'INVALID_ARGUMENT'}}), false);
  assert.equal(fcmDeviceUnregistered({error:{details:[
    {'@type':'type.googleapis.com/google.firebase.fcm.v1.FcmError', errorCode:'UNREGISTERED'},
  ]}}), true);
});
