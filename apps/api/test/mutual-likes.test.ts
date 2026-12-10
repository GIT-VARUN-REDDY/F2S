import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createServer } from 'node:http';
import test from 'node:test';
import { setTimeout as sleep } from 'node:timers/promises';
import { io as connect, type Socket } from 'socket.io-client';
import mongoose from 'mongoose';

const uri = process.env.PAIRZEE_TEST_MONGO;

test('reciprocal hearts suggest both people, without bypassing consent or current exclusions', {
  skip: !uri,
  timeout: 25_000,
}, async () => {
  assert.ok(uri);
  const local = new URL(uri);
  assert.equal(local.protocol, 'mongodb:');
  assert.equal(local.hostname, '127.0.0.1', 'Run only against a disposable localhost database');
  Object.assign(process.env, {
    NODE_ENV: 'test', LOG_LEVEL: 'silent', MONGODB_URI: uri, REDIS_URL: '',
    CLOUDINARY_CLOUD_NAME: 'fixture', CLOUDINARY_API_KEY: 'fixture', CLOUDINARY_API_SECRET: 'fixture',
    JWT_ACCESS_SECRET: 'fixture-only-access-secret-never-deploy',
    JWT_REFRESH_SECRET: 'fixture-only-refresh-secret-never-deploy',
    WORKER_SHARED_SECRET: 'fixture-only-worker-secret-never-deploy',
    PROFILE_FACE_GATE_ENABLED: 'false', DISABLE_WEB_PUSH: 'true', FIREBASE_SERVICE_ACCOUNT_JSON: '',
  });
  const { createApp } = await import('../src/app');
  const { initRealtime } = await import('../src/realtime');
  const { signAccessToken } = await import('../src/lib/tokens');
  const { Swipe, Block } = await import('../src/models/Social');
  const { User } = await import('../src/models/User');
  const { Notification } = await import('../src/models/Content');
  const { Pair, PairRequest } = await import('../src/models/Pair');
  const dbName = `pairzee_mutual_test_${process.pid}_${Date.now()}`;
  await mongoose.connect(uri, { dbName, autoIndex: false, serverSelectionTimeoutMS: 4000 });
  const server = createServer(createApp());
  const realtime = await initRealtime(server);
  const sockets: Socket[] = [];
  try {
    await Promise.all([Swipe.createIndexes(), Block.createIndexes(), PairRequest.createIndexes()]);
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    const address = server.address();
    assert.ok(address && typeof address === 'object');
    const origin = `http://127.0.0.1:${address.port}`;
    const [a, b, c, d] = await User.create(['Ari', 'Nila', 'Cia', 'Drew'].map((name) => ({
      email: `${name.toLowerCase()}@example.test`, name, onboarded: true, discoverable: true,
    })));
    const [aid, bid, cid] = [a, b, c].map((user) => String(user._id));
    const request = async (account: string, route: string, body?: object, expected = 200) => {
      const response = await fetch(`${origin}/api${route}`, {
        method: body ? 'POST' : 'GET',
        headers: {
          Authorization: `Bearer ${signAccessToken(account)}`,
          'X-Client-Platform': 'mobile', 'Content-Type': 'application/json',
        },
        ...(body ? { body: JSON.stringify(body) } : {}),
      });
      const json = await response.json() as { items?: Array<{ id: string; name: string }>; paired?: boolean };
      assert.equal(response.status, expected, `HTTP ${response.status} ${route}: ${JSON.stringify(json)}`);
      return json;
    };
    const like = (from: string, to: string, action = 'heart') =>
      request(from, '/discover/swipe', { userId: to, action });
    const read = (account: string) => request(account, '/discover/mutual-likes');
    const pairNow = (account: string, to: string, expected: number) =>
      request(account, '/pairs/requests/mutual-like', { to }, expected);

    async function socket(account: string) {
      const data = await request(account, '/auth/socket-token') as { token?: string };
      assert.ok(data.token);
      const client = connect(origin, {
        transports: ['websocket'], auth: { token: data.token }, autoConnect: false, reconnection: false,
      });
      sockets.push(client);
      const ready = socketEvent(client, 'connect');
      client.connect();
      await ready;
      return client;
    }
    const [as, bs, cs] = await Promise.all([socket(aid), socket(bid), socket(cid)]);
    const hints = [0, 0, 0];
    for (const [index, client] of [as, bs, cs].entries()) {
      client.on('discover:mutual-likes-changed', (...payload: unknown[]) => {
        assert.deepEqual(payload, []);
        hints[index]++;
      });
    }
    await like(aid, bid);
    await sleep(80);
    assert.deepEqual(hints, [0, 0, 0]);
    assert.deepEqual((await read(aid)).items, []);
    assert.deepEqual((await read(bid)).items, []);
    await pairNow(aid, bid, 409);
    await request(aid, '/pairs/requests/MUTUAL-LIKE/', { to: bid }, 409);
    assert.equal(await PairRequest.countDocuments(), 0);

    const match = Promise.all([socketEvent(as, 'discover:mutual-likes-changed'), socketEvent(bs, 'discover:mutual-likes-changed')]);
    await like(bid, aid);
    await match;
    await like(bid, aid); // Retrying does not create another suggestion or request.
    await sleep(80);
    assert.deepEqual(hints, [1, 1, 0]);
    assert.deepEqual((await read(aid)).items, [{ id: bid, name: 'Nila' }]);
    assert.deepEqual((await read(bid)).items, [{ id: aid, name: 'Ari' }]);
    assert.equal(await Pair.countDocuments(), 0);
    assert.equal(await PairRequest.countDocuments(), 0);

    await like(bid, aid, 'wave');
    assert.deepEqual((await read(aid)).items, []);
    await pairNow(aid, bid, 409);
    await like(bid, aid);

    const block = await Block.create({ blocker: b._id, blocked: a._id });
    assert.deepEqual((await read(aid)).items, []);
    assert.deepEqual((await read(bid)).items, []);
    await pairNow(aid, bid, 404);
    await block.deleteOne();

    await User.updateOne({ _id: b._id }, { discoverable: false });
    assert.deepEqual((await read(aid)).items, []);
    assert.deepEqual((await read(bid)).items, []);
    await pairNow(aid, bid, 404);
    await User.updateOne({ _id: b._id }, { discoverable: true });

    const otherPair = await Pair.create({ members: [c._id, d._id], status: 'active' });
    await User.updateMany({ _id: { $in: [c._id, d._id] } }, { pairId: otherPair._id });
    await Swipe.create([{ from: a._id, to: c._id, action: 'heart' }, { from: c._id, to: a._id, action: 'heart' }]);
    assert.deepEqual((await read(aid)).items, [{ id: bid, name: 'Nila' }]);
    assert.deepEqual((await read(cid)).items, []);
    await pairNow(aid, cid, 409);

    const first = await pairNow(aid, bid, 201);
    assert.equal(first.paired, false);
    assert.equal(await Pair.countDocuments(), 1);
    assert.deepEqual((await read(aid)).items, []);
    assert.deepEqual((await read(bid)).items, [{ id: aid, name: 'Ari' }]);
    await pairNow(aid, bid, 409);
    assert.equal(await PairRequest.countDocuments(), 1);

    // Open/read and clear are strictly account-scoped. Removing the alert
    // must not cancel the request; the second account can still accept below.
    const notices = await Notification.create([
      { user: b._id, type: 'system' },
      { user: b._id, type: 'pair_request', data: { sample: true } },
      { user: a._id, type: 'system' },
    ]);
    await request(bid, '/notifications/read', {});
    assert.equal(await Notification.countDocuments({ user: b._id, readAt: null }), 0);
    assert.ok(await Notification.exists({ _id: notices[2]._id, readAt: null }));
    const clear = await fetch(`${origin}/api/notifications/all`, {
      method: 'DELETE',
      headers: {
        Authorization: `Bearer ${signAccessToken(bid)}`,
        'X-Client-Platform': 'mobile',
      },
    });
    assert.equal(clear.status, 200);
    assert.equal(await Notification.countDocuments({ user: b._id }), 0);
    assert.ok(await Notification.exists({ _id: notices[2]._id }));
    assert.ok(await PairRequest.exists({ from: a._id, to: b._id, status: 'pending' }));

    const approved = await pairNow(bid, aid, 201);
    assert.equal(approved.paired, true);
    assert.equal(await Pair.countDocuments({ members: a._id, status: 'active' }), 1);
    assert.deepEqual((await read(aid)).items, []);
    assert.deepEqual((await read(bid)).items, []);
    await pairNow(bid, aid, 409);
    assert.ok(await Pair.exists({ _id: otherPair._id, status: 'active' }));
  } finally {
    for (const socket of sockets) socket.disconnect();
    await realtime.close();
    await new Promise<void>((resolve) => server.close(() => resolve()));
    try { await mongoose.connection.dropDatabase(); } finally { await mongoose.disconnect(); }
  }
});

function socketEvent(socket: Socket, label: string) {
  return new Promise<void>((resolve, reject) => {
    function complete() {
      clearTimeout(timer);
      resolve();
    }
    const timer = setTimeout(() => {
      socket.off(label, complete);
      reject(new Error(`No ${label} signal`));
    }, 4_000);
    socket.once(label, complete);
  });
}
