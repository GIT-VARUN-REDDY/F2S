import assert from 'node:assert/strict';
import { generateKeyPairSync, randomUUID } from 'node:crypto';
import { setTimeout as delay } from 'node:timers/promises';
import { once } from 'node:events';
import { createServer } from 'node:http';
import test from 'node:test';
import mongoose from 'mongoose';
import {
  availabilitySchema, changeAvailability, freeTogetherResponse,
  type AvailabilityInput, type FreeTogetherState,
} from '../src/lib/free-together';

const aScope = { pairId: 'aaaaaaaaaaaaaaaaaaaaaaaa', memberId: 'alice', partnerId: 'bob' };
const bScope = { ...aScope, memberId: 'bob', partnerId: 'alice' };
const now = new Date('2026-12-23T10:00:00.000Z');
const later = (seconds: number) => new Date(now.getTime() + seconds * 1000);
const request = (minutes: AvailabilityInput['minutes'], requestId = randomUUID()): AvailabilityInput =>
  ({ pairId: aScope.pairId, minutes, requestId });

test('strict duration, pair and request validation', () => {
  for (const min of [5, 15, 30, null]) {
    assert.ok(availabilitySchema.safeParse(request(min as AvailabilityInput['minutes'])).success);
  }
  for (const bad of [
    { ...request(5), minutes: 0 }, { ...request(5), minutes: 31 },
    { ...request(5), minutes: '5' }, { ...request(5), pairId: 'other' },
    { ...request(5), requestId: 'bad' }, { ...request(5), partnerId: 'bob' },
  ]) assert.equal(availabilitySchema.safeParse(bad).success, false);
});

test('solo window is private and overlap uses the earlier server deadline', () => {
  const a = changeAvailability(aScope, null, request(15), now)!;
  assert.deepEqual(freeTogetherResponse(bScope, a, later(1)), {
    pairId: aScope.pairId, serverNow: later(1).toISOString(), myUntil: null, overlapUntil: null, matchId: null,
  });
  const b = changeAvailability(bScope, a, request(5), later(4))!;
  assert.equal(freeTogetherResponse(aScope, b, later(5)).overlapUntil, later(304).toISOString());
  assert.equal(freeTogetherResponse(bScope, b, later(5)).matchId, b.match!.id);
  assert.equal(freeTogetherResponse(aScope, b, later(304)).matchId, null);
  assert.equal(freeTogetherResponse(bScope, b, later(304)).myUntil, null);
  assert.equal(freeTogetherResponse(aScope, b, later(900)).myUntil, null);
});

test('retries after later changes cannot resurrect cancelled or expired availability', () => {
  const intent = request(15);
  const first = changeAvailability(aScope, null, intent, now)!;
  assert.equal(changeAvailability(aScope, first, intent, later(4)), null);
  const cancelled = changeAvailability(aScope, first, request(null), later(5))!;
  assert.equal(changeAvailability(aScope, cancelled, intent, later(10)), null);
  assert.equal(changeAvailability(aScope, cancelled, intent, later(901)), null);
  assert.equal(cancelled.expiresAt.getTime(), later(3605).getTime());
});

test('extensions preserve match identity; withdrawal breaks overlap; new rapid matches suppress repeated push only', () => {
  const a = changeAvailability(aScope, null, request(5), now)!;
  const b = changeAvailability(bScope, a, request(5), later(1))!;
  assert.equal(b.match!.pushAllowed, true);
  const extended = changeAvailability(aScope, b, request(15), later(2))!;
  assert.equal(extended.match!.id, b.match!.id);
  const stopped = changeAvailability(aScope, extended, request(null), later(3))!;
  assert.equal(stopped.match, null);
  const again = changeAvailability(aScope, stopped, request(5), later(4))!;
  assert.notEqual(again.match!.id, b.match!.id);
  assert.equal(again.match!.pushAllowed, false);
  assert.throws(() => changeAvailability({ ...aScope, pairId: 'other' }, null, request(5), now),
    { code: 'FREE_TOGETHER_PAIR_CHANGED' });
});

const mongo = process.env.PAIRZEE_TEST_MONGO;
test('Free Together HTTP uses real Mongo CAS, private opt-ins, scoped invitations, cancellation and expiration', {
  skip: !mongo,
  timeout: 30_000,
}, async (t) => {
  assert.ok(mongo);
  const uri = new URL(mongo);
  assert.equal(uri.protocol, 'mongodb:');
  assert.equal(uri.hostname, '127.0.0.1', 'Use only disposable Mongo on localhost');
  const key = generateKeyPairSync('rsa', { modulusLength: 2048 }).privateKey.export({ type: 'pkcs8', format: 'pem' });
  Object.assign(process.env, {
    NODE_ENV: 'test', LOG_LEVEL: 'silent', MONGODB_URI: mongo,
    CLOUDINARY_CLOUD_NAME: 'test', CLOUDINARY_API_KEY: 'test', CLOUDINARY_API_SECRET: 'test',
    JWT_ACCESS_SECRET: 'fixture-only-access-secret-never-deploy',
    JWT_REFRESH_SECRET: 'fixture-only-refresh-secret-never-deploy',
    WORKER_SHARED_SECRET: 'fixture-only-worker-secret-never-deploy',
    PAIRZEE_FREE_TOGETHER_PREVIEW: 'true',
    PROFILE_FACE_GATE_ENABLED: 'true',
    CHAT_NOTIFICATION_RETENTION_24H: 'true',
    DISABLE_WEB_PUSH: 'true',
    FIREBASE_SERVICE_ACCOUNT_JSON: JSON.stringify({
      project_id: 'local-fixture-only', client_email: 'fixture@example.test', private_key: key,
    }),
  });
  const { createApp } = await import('../src/app');
  const { env } = await import('../src/config/env');
  const { signAccessToken } = await import('../src/lib/tokens');
  const { Pair } = await import('../src/models/Pair');
  const { User } = await import('../src/models/User');
  const { Notification } = await import('../src/models/Content');
  const { claimFcmDevice } = await import('../src/models/FcmDevice');
  const { sendPush } = await import('../src/lib/push');
  const fcm: Array<{
    token: string;
    data: Record<string, string>;
    notification: { title: string; body: string };
    android: { ttl: string; notification: { visibility: string } };
  }> = [];
  const realFetch = globalThis.fetch;
  t.mock.method(globalThis, 'fetch', async (...[input, init]: Parameters<typeof fetch>) => {
    const url = new URL(typeof input === 'string' || input instanceof URL ? input : input.url);
    if (url.hostname === '127.0.0.1') return realFetch(input, init);
    if (url.href === 'https://oauth2.googleapis.com/token') {
      return Response.json({ access_token: 'fixture-only', expires_in: 3600 });
    }
    if (url.href === 'https://fcm.googleapis.com/v1/projects/local-fixture-only/messages:send') {
      fcm.push(JSON.parse(String(init?.body)).message);
      return Response.json({ name: 'fixture-message' });
    }
    throw new Error('Unexpected outbound request from the local fixture');
  });
  const { Block } = await import('../src/models/Social');
  const { setIO } = await import('../src/realtime/bus');
  const { FREE_TOGETHER_COLLECTION } = await import('../src/lib/free-together-storage');
  const emitted: { user: string; event: string; payload: unknown }[] = [];
  // Capture the exact per-account socket emissions without needing a remote
  // push provider or another server process.
  setIO({ to: (user: string) => ({ emit: (event: string, payload: unknown) => emitted.push({ user, event, payload }) }) } as unknown as Parameters<typeof setIO>[0]);

  await mongoose.connect(mongo, {
    autoIndex: false, dbName: `pairzee_free_together_fixture_${process.pid}_${Date.now()}`,
    serverSelectionTimeoutMS: 4000,
  });
  env.PAIRZEE_FREE_TOGETHER_PREVIEW = false;
  const off = createServer(createApp());
  env.PAIRZEE_FREE_TOGETHER_PREVIEW = true;
  const server = createServer(createApp());
  try {
    for (const s of [off, server]) {
      s.listen(0, '127.0.0.1'); await once(s, 'listening');
    }
    const photo = { publicId: 'fixture', width: 100, height: 100, faceCheckRevision: 1 };
    const [ari, nila, other] = await User.create([
      { email: 'ari@example.test', name: 'Ari', onboarded: true, photos: [photo] },
      { email: 'nila@example.test', name: 'Nila', onboarded: true, photos: [photo] },
      { email: 'other@example.test', name: 'Other', onboarded: true, photos: [photo] },
    ]);
    assert.ok(ari && nila && other);
    const pair = await Pair.create({ members: [ari._id, nila._id] });
    const pairId = String(pair._id);
    await User.updateMany({ _id: { $in: [ari._id, nila._id] } }, { $set: { pairId: pair._id } });
    const a = String(ari._id), n = String(nila._id), o = String(other._id);
    await Promise.all([
      claimFcmDevice(ari._id, 'test-ari-device', 'android'),
      claimFcmDevice(nila._id, 'test-nila-device', 'android'),
      claimFcmDevice(other._id, 'test-outsider-device', 'android'),
    ]);
    const call = async (user?: string, body?: object, path = '/pairs/current/free-together', s = server, method?: string) => {
      const address = s.address();
      assert.ok(address && typeof address === 'object');
      const response = await fetch(`http://127.0.0.1:${address.port}/api${path}`, {
        method: method ?? (body ? 'PUT' : 'GET'),
        headers: { ...(user ? { Authorization: `Bearer ${signAccessToken(user)}` } : {}), 'Content-Type': 'application/json' },
        body: body ? JSON.stringify(body) : undefined,
      });
      const json = await response.json() as ReturnType<typeof freeTogetherResponse> & {
        error: { code: string }, items: { type: string; data: Record<string, string> }[], unread: number,
      };
      return { status: response.status, cache: response.headers.get('cache-control'), json };
    };
    const input = (minutes: AvailabilityInput['minutes'], requestId = randomUUID()) => ({ pairId, minutes, requestId });
    assert.equal((await call(a, undefined, undefined, off)).status, 404);
    assert.equal((await call()).status, 401);
    assert.equal((await call(o)).status, 403);
    assert.equal((await call(a, input(15), undefined, server)).cache, 'private, no-store');
    assert.equal(emitted.filter((e) => e.user === `user:${n}`).length, 0, 'solo availability must not leak as a hint');
    assert.equal(await Notification.countDocuments(), 0);
    assert.equal(fcm.length, 0);
    assert.equal((await call(n)).json.myUntil, null);
    await call(a, input(null));

    // Two simultaneous opt-ins on the empty state, plus retransmission.
    emitted.length = 0;
    const ai = input(5), ni = input(15);
    const both = await Promise.all([call(a, ai), call(n, ni), call(n, ni), call(a, ai)]);
    assert.ok(both.every((r) => r.status === 200));
    const [ar, nr] = await Promise.all([call(a), call(n)]);
    const matchId = ar.json.matchId;
    assert.ok(matchId);
    assert.equal(nr.json.matchId, matchId);
    assert.equal(ar.json.overlapUntil, ar.json.myUntil);
    assert.equal(nr.json.overlapUntil, ar.json.myUntil);
    assert.equal(await Notification.countDocuments({ type: 'free_together' }), 2);
    // FCM remains independent of socket delivery and carries no names or clock
    // details beyond the matched invitation deadline. Remote calls are mocked.
    for (let i = 0; i < 100 && fcm.length < 2; i++) await delay(20);
    assert.deepEqual(fcm.map((m) => m.token).sort(), ['test-ari-device', 'test-nila-device']);
    for (const m of fcm) {
      assert.deepEqual(m.notification, { title: 'Pairzee invitation', body: 'Open Pairzee to see your invitation.' });
      assert.equal(m.data.matchId, matchId);
      assert.equal(m.data.pairId, pairId);
      assert.equal(m.data.type, 'free_together');
      assert.equal(Number(m.data.expiresAt), Date.parse(ar.json.overlapUntil!));
      assert.ok(parseInt(m.android.ttl) > 0 && parseInt(m.android.ttl) <= 300);
      assert.equal(m.android.notification.visibility, 'PRIVATE');
    }
    const payload = { title: 'Pairzee invitation', body: 'Open Pairzee to see your invitation.',
      url: '/pair', channelId: 'general' as const, expiresAt: Date.now() + 30_000, data: { type: 'free_together' } };
    await sendPush(a, payload, () => true, { stillRelevant: async () => false });
    await User.updateOne({ _id: nila._id }, { $set: { 'settings.dnd': true } });
    await sendPush(n, payload);
    assert.equal(fcm.length, 2, 'cancelled guard and DND suppress delivery');
    await User.updateOne({ _id: nila._id }, { $set: { 'settings.dnd': false } });
    const notices = emitted.filter((e) => e.event === 'notification:new');
    assert.deepEqual(notices.map((e) => e.user).sort(), [`user:${a}`, `user:${n}`].sort());
    for (const id of [a, n]) {
      const inbox = await call(id, undefined, '/notifications');
      assert.equal(inbox.json.items[0]?.type, 'free_together');
      assert.equal(inbox.json.items[0]?.data.matchId, matchId);
      assert.equal(inbox.json.unread, 1);
    }
    assert.equal(await Notification.countDocuments({ type: 'free_together', actor: null, retentionExpiresAt: new Date(ar.json.overlapUntil!) }), 2);
    await call(a, undefined, '/notifications/all', server, 'DELETE');
    await call(a);
    assert.equal(await Notification.countDocuments({ type: 'free_together', user: ari._id }), 0,
      'cleared invite cannot be recreated by a repeated read');
    assert.equal(await Notification.countDocuments({ type: 'free_together', user: nila._id }), 1);

    const withdrawn = await call(a, input(null));
    assert.equal(withdrawn.json.matchId, null);
    assert.equal((await call(n)).json.matchId, null);
    assert.equal((await call(a, ai)).json.myUntil, null, 'old request cannot reactivate a cancelled window');
    assert.equal((await call(n, undefined, '/notifications')).json.unread, 0);

    // Rapid re-match uses a distinct match ID but avoids repeated push spam.
    const rematch = await call(a, input(5));
    assert.ok(rematch.json.matchId && rematch.json.matchId !== matchId);
    const db = mongoose.connection.db!;
    const windows = db.collection<FreeTogetherState>(FREE_TOGETHER_COLLECTION);
    const stored = await windows.findOne({ _id: pairId });
    assert.equal(stored?.match?.pushAllowed, false);
    assert.equal(fcm.length, 2);
    assert.equal((await windows.indexes()).find((idx) => idx.key.expiresAt === 1)?.expireAfterSeconds, 0);
    await windows.updateOne({ _id: pairId }, { $set: {
      'match.until': new Date(Date.now() - 1000), [`members.${a}.until`]: new Date(Date.now() - 1000),
    } });
    // Even if Mongo hasn't swept the expired notice, no stale response/inbox.
    assert.equal((await call(a)).json.matchId, null);
    assert.equal((await call(a, undefined, '/notifications')).json.unread, 0);
    assert.equal((await call(n, undefined, '/notifications')).json.unread, 0);

    await call(a, input(5));
    await Block.create({ blocker: nila._id, blocked: ari._id });
    assert.equal((await call(a)).json.error.code, 'PAIR_ENDED');
    assert.equal((await call(a, undefined, '/notifications')).json.unread, 0);
    await Block.deleteMany({ blocker: nila._id, blocked: ari._id });
    await User.updateOne({ _id: nila._id }, { $set: { photos: [] } });
    assert.equal((await call(a)).json.error.code, 'PAIR_ENDED');
    await User.updateOne({ _id: nila._id }, { $set: { photos: [photo] } });
    await User.updateOne({ _id: other._id }, { $set: { pairId: pair._id } });
    assert.equal((await call(o)).json.error.code, 'PAIR_ENDED');
    await Pair.updateOne({ _id: pair._id }, { $set: { status: 'ended' } });
    assert.equal((await call(a)).json.error.code, 'PAIR_ENDED');
    const newPair = await Pair.create({ members: [ari._id, other._id] });
    await User.updateMany({ _id: { $in: [ari._id, other._id] } }, { $set: { pairId: newPair._id } });
    assert.equal((await call(a, input(30))).json.error.code, 'FREE_TOGETHER_PAIR_CHANGED');
    const fresh = await call(a);
    assert.equal(fresh.json.pairId, String(newPair._id));
    assert.equal(fresh.json.myUntil, null);
    assert.equal(fresh.json.matchId, null);
    assert.equal((await call(a, undefined, '/notifications')).json.unread, 0);
  } finally {
    for (const s of [off, server]) if (s.listening) await new Promise<void>((resolve) => {
      s.close(() => resolve()); s.closeAllConnections();
    });
    await mongoose.connection.dropDatabase();
    await mongoose.disconnect();
  }
});
