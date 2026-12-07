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

test('call ring and dismissal are data-only on enrolled Android, with the legacy alert preserved', async () => {
  const { fcmDeviceMessage } = await import('../src/lib/push');
  const now = 1_000_000;
  const ring = {
    title: 'Incoming Pairzee call', body: 'Open Pairzee to answer', url: '/pair',
    nativeCall: 'ring' as const, channelId: 'calls' as const, expiresAt: now + 45_000,
    eventId: 'call-id', data: { type: 'call', mode: 'audio', callId: 'call-id', pairId: 'pair-id' },
  };
  const older = { token: 'legacy', platform: 'android' as const };
  const newer = { token: 'native', platform: 'android' as const, nativeCallUi: 2 as const };
  const legacyMessage = fcmDeviceMessage('account', older, ring, now, true);
  assert.ok(legacyMessage && 'notification' in legacyMessage);
  const beta5 = fcmDeviceMessage('account', { ...older, nativeCallUi: 1 }, ring, now, true);
  assert.ok(beta5 && 'notification' in beta5);
  const flagOff = fcmDeviceMessage('account', newer, ring, now);
  assert.ok(flagOff && 'notification' in flagOff);

  const nativeMessage = fcmDeviceMessage('account', newer, ring, now, true);
  assert.ok(nativeMessage && !('notification' in nativeMessage));
  assert.deepEqual(nativeMessage.data, {
    type: 'native_call_ring_v2', mode: 'audio', callId: 'call-id', pairId: 'pair-id',
    url: '/pair', channelId: 'calls', recipientId: 'account', expiresAt: '1045000',
    eventId: 'call-id',
  });
  assert.equal(nativeMessage.android.ttl, '45s');
  const dismiss = { ...ring, nativeCall: 'dismiss' as const };
  assert.equal(fcmDeviceMessage('account', older, dismiss, now), null);
  const nativeDismiss = fcmDeviceMessage('account', newer, dismiss, now, true);
  assert.equal((nativeDismiss?.data as Record<string, string> | undefined)?.type, 'native_call_dismiss_v2');
  assert.equal(fcmDeviceMessage('account', newer, ring, now + 45_001), null);
  const chat = fcmDeviceMessage('account', newer, { ...ring, nativeCall: undefined, channelId: 'messages' }, now);
  assert.ok(chat && 'notification' in chat);
});

test('native call rollout requires explicit account inclusion as well as the global switch', async () => {
  const { nativeCallCanaryEnabled, fcmDeviceMessage } = await import('../src/lib/push');
  const allowed = '507f1f77bcf86cd799439011';
  const other = '507f1f77bcf86cd799439012';
  const accounts = new Set([allowed]);
  const now = 1_000_000;
  const ring = {
    title: 'Incoming Pairzee call', body: 'Open Pairzee to answer', url: '/pair',
    nativeCall: 'ring' as const, channelId: 'calls' as const, expiresAt: now + 45_000,
    data: { type: 'call', mode: 'audio', callId: 'call-id', pairId: 'pair-id', ringOrder: String(now) },
  };
  const device = { token: 'new', platform: 'android' as const, nativeCallUi: 2 as const };
  for (const [id, flag, list] of [
    [allowed, undefined, accounts], [allowed, false, accounts],
    [other, true, accounts], [allowed, true, new Set<string>()],
  ] as const) {
    const enabled = nativeCallCanaryEnabled(id, flag, list);
    const msg = fcmDeviceMessage(id, device, ring, now, enabled);
    assert.ok(msg && 'notification' in msg);
    assert.equal(fcmDeviceMessage(id, device, { ...ring, nativeCall: 'dismiss' }, now, enabled), null);
  }
  const msg = fcmDeviceMessage(allowed, device, ring, now, nativeCallCanaryEnabled(allowed, true, accounts));
  assert.ok(msg && !('notification' in msg));
  assert.equal((msg.data as Record<string, string>).ringOrder, String(now));
  assert.equal('from' in msg.data, false, 'from is reserved by Firebase');
});

test('explicit stable rollout still leaves existing clients on normal alerts', async () => {
  const { nativeCallCanaryEnabled, fcmDeviceMessage } = await import('../src/lib/push');
  const user = '507f1f77bcf86cd799439012';
  const accounts = new Set<string>();
  assert.equal(nativeCallCanaryEnabled(user, false, accounts, true), false);
  assert.equal(nativeCallCanaryEnabled(user, true, accounts), false);
  const enabled = nativeCallCanaryEnabled(user, true, accounts, true);
  assert.equal(enabled, true);
  const now = 1_000_000;
  const payload = {
    title: 'Incoming Pairzee call', body: 'Open Pairzee to answer', url: '/pair',
    nativeCall: 'ring' as const, channelId: 'calls' as const, expiresAt: now + 45_000,
  };
  for (const device of [
    { token: 'legacy-android', platform: 'android' as const, nativeCallUi: 1 as const },
    { token: 'unmanaged-android', platform: 'android' as const },
    { token: 'ios', platform: 'ios' as const, nativeCallUi: 2 as const },
  ]) {
    const push = fcmDeviceMessage(user, device, payload, now, enabled);
    assert.ok(push && 'notification' in push);
    assert.equal(fcmDeviceMessage(user, device, { ...payload, nativeCall: 'dismiss' }, now, enabled), null);
  }
  const stable = fcmDeviceMessage(user, { token: 'stable', platform: 'android', nativeCallUi: 2 }, payload, now, enabled);
  assert.equal(stable && 'notification' in stable, false);
});
