import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createServer } from 'node:http';
import { setTimeout as sleep } from 'node:timers/promises';
import test from 'node:test';
import mongoose from 'mongoose';

const uri = process.env.PAIRZEE_TEST_MONGO;

test('24h deletes content but not real pending requests, active pairs or current chat', {
  skip: !uri,
  timeout: 25_000,
}, async () => {
  assert.ok(uri);
  const local = new URL(uri);
  assert.equal(local.protocol, 'mongodb:');
  assert.equal(local.hostname, '127.0.0.1', 'Run only against a disposable localhost database');

  Object.assign(process.env, {
    NODE_ENV: 'test', LOG_LEVEL: 'silent', MONGODB_URI: uri, REDIS_URL: '',
    CLOUDINARY_CLOUD_NAME: 'test', CLOUDINARY_API_KEY: 'test', CLOUDINARY_API_SECRET: 'test',
    JWT_ACCESS_SECRET: 'fixture-only-access-secret-never-deploy',
    JWT_REFRESH_SECRET: 'fixture-only-refresh-secret-never-deploy',
    WORKER_SHARED_SECRET: 'fixture-only-worker-secret-never-deploy',
    CHAT_DELIVERY_PREVIEW: 'false', CHAT_OFFLINE_DELIVERY: 'true',
    CHAT_OFFLINE_QUEUE_KEY: Buffer.alloc(32, 13).toString('base64'),
    CHAT_NOTIFICATION_RETENTION_24H: 'true', DISABLE_WEB_PUSH: 'true',
  });
  const { createApp } = await import('../src/app');
  const { env } = await import('../src/config/env');
  const { signAccessToken } = await import('../src/lib/tokens');
  const { notify } = await import('../src/lib/notify');
  const { contentCutoff, CONTENT_RETENTION_MS, scheduleContentRetention, sweepContentRetention } = await import('../src/lib/content-retention');
  const { ensureOfflineChatIndexes, OfflineChatDelivery } = await import('../src/lib/chat-delivery');
  const { Notification, Message } = await import('../src/models/Content');
  const { User } = await import('../src/models/User');
  const { Pair, PairRequest } = await import('../src/models/Pair');

  const dbName = `pairzee_expiry_test_${process.pid}_${Date.now()}`;
  await mongoose.connect(uri, { dbName, autoIndex: false, serverSelectionTimeoutMS: 4000 });
  const server = createServer(createApp());
  try {
    await Promise.all([Notification.createIndexes(), Message.createIndexes(), ensureOfflineChatIndexes()]);
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    const address = server.address();
    assert.ok(address && typeof address === 'object');

    const users = await User.create(['Ari', 'Nila', 'Cia', 'Drew'].map((name) => ({
      email: `${name.toLowerCase()}@example.test`, name, onboarded: true,
    })));
    const [ari, nila, cia, drew] = users.map((user) => user._id);
    const now = Date.now();
    const cutoff = contentCutoff(now);
    const older = new Date(now - hoursMs(26));
    const recent = new Date(now - hoursMs(2));
    const pair = await Pair.create({
      members: [cia, drew], status: 'active',
      stats: { games: 9, wins: { [String(cia)]: 5 }, streak: { userId: cia, count: 2 } },
    });
    await User.updateMany({ _id: { $in: [cia, drew] } }, { pairId: pair._id });

    const pending = await PairRequest.create({ from: ari, to: nila, message: 'Old pending request', createdAt: older });
    const rows = await Notification.create([
      { user: nila, actor: ari, type: 'pair_request', data: { requestId: String(pending._id) }, createdAt: older },
      { user: nila, actor: ari, type: 'reaction', createdAt: cutoff },
      { user: nila, actor: ari, type: 'reaction', createdAt: recent },
    ]);
    const [oldAlert, boundaryAlert, freshAlert] = rows;
    const [oldChat, boundaryChat, freshLegacyChat] = await Message.create([
      { pair: pair._id, sender: cia, kind: 'text', text: 'Old chat', createdAt: older },
      { pair: pair._id, sender: cia, kind: 'text', text: 'At the cutoff', createdAt: cutoff },
      { pair: pair._id, sender: cia, kind: 'text', text: 'Recent legacy chat', createdAt: recent },
    ]);

    const malformed = await mongoose.connection.db!.collection(Message.collection.name).insertOne({
      pair: pair._id, sender: cia, kind: 'text', createdAt: [older],
    });

    const request = async (userId: unknown, path: string, method = 'GET', body?: object): Promise<any> => {
      const response = await fetch(`http://127.0.0.1:${address.port}/api${path}`, {
        method,
        headers: {
          Authorization: `Bearer ${signAccessToken(String(userId))}`,
          'X-Client-Platform': 'mobile',
          'Content-Type': 'application/json',
        },
        ...(body ? { body: JSON.stringify(body) } : {}),
      });
      const json = await response.json();
      assert.ok(response.ok, `HTTP ${response.status} ${path}: ${JSON.stringify(json)}`);
      return json;
    };

    // The feature flag can be staged without touching existing data.
    env.CHAT_NOTIFICATION_RETENTION_24H = false;
    const disabled = await request(nila, '/notifications');
    assert.equal(disabled.items.length, 3);
    assert.equal(disabled.retentionSeconds, undefined);
    env.CHAT_NOTIFICATION_RETENTION_24H = true;

    // The entire inbox and unread count honor expiry before the purge runs.
    const inbox = await request(nila, '/notifications');
    assert.deepEqual(inbox.items.map((item: any) => item.id), [String(freshAlert._id)]);
    assert.equal(inbox.retentionSeconds, 86_400);
    assert.equal(inbox.unread, 1);
    await request(nila, '/notifications/read', 'POST', { ids: [String(oldAlert._id)] });
    assert.equal((await Notification.findById(oldAlert._id).lean())?.readAt, null);

    // Use the normal Android endpoint, then simulate time by expiring its mailbox row.
    const currentMessage = (await request(cia, '/chat/messages', 'POST',
      { kind: 'text', text: 'Current encrypted chat', clientId: 'fixture-current-chat' })).message;
    const expiredMessage = (await request(cia, '/chat/messages', 'POST',
      { kind: 'text', text: 'Expired encrypted chat', clientId: 'fixture-expired-chat' })).message;
    await OfflineChatDelivery.updateOne({ _id: expiredMessage.id }, { $set: { expiresAt: older } });
    assert.deepEqual((await request(drew, '/chat/messages')).items.map((msg: any) => msg.id), [currentMessage.id]);

    // A deliberately tiny batch proves the migration bounds and the inclusive deletion threshold.
    assert.deepEqual(await sweepContentRetention(now, 1), {
      deletedNotifications: 1, deletedMessages: 1, stamped: 2,
    });
    assert.ok(await Notification.exists({ _id: boundaryAlert._id }));
    assert.ok(await Message.exists({ _id: boundaryChat._id }));
    assert.equal(await Notification.exists({ _id: oldAlert._id }), null);
    assert.equal(await Message.exists({ _id: oldChat._id }), null);
    assert.deepEqual(await sweepContentRetention(now, 1), {
      deletedNotifications: 1, deletedMessages: 1, stamped: 0,
    });
    assert.deepEqual(await sweepContentRetention(now, 1), {
      deletedNotifications: 0, deletedMessages: 0, stamped: 0,
    });
    assert.equal(await Notification.exists({ _id: boundaryAlert._id }), null);
    assert.equal(await Message.exists({ _id: boundaryChat._id }), null);

    assert.ok(await Message.exists({ _id: malformed.insertedId }), 'Unknown timestamps need manual review');

    // Existing current records are stamped once; new notices are stamped at creation.
    assert.equal((await Notification.findById(freshAlert._id).lean())?.retentionExpiresAt?.getTime(),
      recent.getTime() + CONTENT_RETENTION_MS);
    assert.equal((await Message.findById(freshLegacyChat._id).lean())?.retentionExpiresAt?.getTime(),
      recent.getTime() + CONTENT_RETENTION_MS);
    const newAlert = await notify(ari, 'system');
    assert.ok(newAlert);
    assert.equal(newAlert.retentionExpiresAt?.getTime(), newAlert.createdAt.getTime() + CONTENT_RETENTION_MS);
    for (const model of [Notification, Message] as const) {
      const idx = (await model.collection.indexes()).find((index) => index.key.retentionExpiresAt === 1);
      assert.equal(idx?.expireAfterSeconds, 0);
    }
    assert.deepEqual((await request(drew, '/chat/messages')).items.map((msg: any) => msg.id), [currentMessage.id]);
    assert.equal((await Pair.findById(pair._id).lean())?.stats.games, 9);
    assert.equal(await User.countDocuments(), 4);

    const scheduleFixture = await Notification.create({ user: ari, type: 'system', createdAt: older });
    const stop = scheduleContentRetention();
    try {
      await waitDeleted(async () => !await Notification.exists({ _id: scheduleFixture._id }));
    } finally {
      await stop();
    }
    if (process.env.PAIRZEE_TEST_FAST_TTL === 'true') {
      // Only opt in on a disposable Mongo started with ttlMonitorSleepSecs=1.
      // The API worker is stopped; these are purged by MongoDB itself.
      const ttlAt = new Date(now - 1_000);
      const ttlAlert = await Notification.create({ user: ari, type: 'system', retentionExpiresAt: ttlAt });
      const ttlMessage = await Message.create({
        pair: pair._id, kind: 'text', text: 'TTL-only fixture', retentionExpiresAt: ttlAt,
      });
      await waitDeleted(async () =>
        !await Notification.exists({ _id: ttlAlert._id }) && !await Message.exists({ _id: ttlMessage._id }),
      );
    }

    // Expiring the inbox notification does not hide or terminate the pending request.
    const pendingPage = await request(nila, '/pairs/requests');
    assert.deepEqual(pendingPage.items.map((item: any) => item.id), [String(pending._id)]);
    await request(nila, `/pairs/requests/${pending._id}/accept`, 'POST');
    assert.equal((await PairRequest.findById(pending._id).lean())?.status, 'accepted');
    assert.ok((await request(nila, '/pairs/current')).pair);
  } finally {
    await new Promise<void>((resolve) => server.close(() => resolve()));
    try { await mongoose.connection.dropDatabase(); } finally { await mongoose.disconnect(); }
  }
});

function hoursMs(hours: number) { return hours * 60 * 60 * 1000; }

async function waitDeleted(predicate: () => Promise<boolean>) {
  const deadline = Date.now() + 4_000;
  while (Date.now() < deadline) {
    if (await predicate()) return;
    await sleep(50);
  }
  assert.fail('Expired fixture was not deleted');
}
