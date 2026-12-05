import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createServer } from 'node:http';
import test from 'node:test';
import mongoose, {type FilterQuery, type UpdateQuery} from 'mongoose';
import type {IUser} from '../src/models/User';
import { makeActivityHeartbeat } from '../src/lib/activity-heartbeat';
import { ensureDatabaseIndexes } from '../src/lib/database-indexes';

test('advisory activity writes are coalesced and bounded without retaining completed work', async () => {
  let failures = 0;
  const heartbeat = makeActivityHeartbeat(() => { failures++; });
  const observed = new Date(1000);
  const current = new Date(12000);
  const started: string[] = [];
  const finish: (() => void)[] = [];
  const write = (id: string) => (previous: Date, now: Date) => {
    assert.equal(previous, observed);
    assert.equal(now, current);
    started.push(id);
    return new Promise<void>((resolve) => finish.push(resolve));
  };
  heartbeat('recent', current, current, write('recent'));
  for (let i = 0; i < 80; i++) {
    heartbeat(String(i), observed, current, write(String(i)));
    heartbeat(String(i), observed, current, write(String(i)));
  }
  await Promise.resolve();
  assert.equal(started.length, 64);
  assert.equal(new Set(started).size, 64);
  for (const done of finish) done();
  await new Promise<void>((resolve) => setImmediate(resolve));
  heartbeat('overflow-retry', observed, current, write('overflow-retry'));
  heartbeat('retry-error', observed, current, async () => { throw Error('DB temporarily unavailable'); });
  await new Promise<void>((resolve) => setImmediate(resolve));
  assert.equal(started.at(-1), 'overflow-retry');
  assert.equal(failures, 1);
  heartbeat('retry-error', observed, current, write('retry-error'));
  await Promise.resolve();
  assert.equal(started.at(-1), 'retry-error');
  for (const done of finish) done();
});

const uri = process.env.PAIRZEE_TEST_MONGO;
test('warm database startup avoids individual index writes; API does not wait on activity writes', {
  skip: !uri, timeout: 20000,
}, async (t) => {
  assert.ok(uri);
  const url = new URL(uri);
  assert.equal(url.protocol, 'mongodb:');
  assert.equal(url.hostname, '127.0.0.1', 'Only use a disposable local database');
  Object.assign(process.env, {
    NODE_ENV: 'test', LOG_LEVEL: 'silent', MONGODB_URI: uri,
    CLOUDINARY_CLOUD_NAME: 'test', CLOUDINARY_API_KEY: 'test', CLOUDINARY_API_SECRET: 'test',
    JWT_ACCESS_SECRET: 'fixture-only-access-secret-never-deploy',
    JWT_REFRESH_SECRET: 'fixture-only-refresh-secret-never-deploy',
    WORKER_SHARED_SECRET: 'fixture-only-worker-secret-never-deploy',
  });
  const { createApp } = await import('../src/app');
  const { signAccessToken } = await import('../src/lib/tokens');
  const { User } = await import('../src/models/User');
  const { Block } = await import('../src/models/Social');
  const { blockedWith, isBlockedBetween } = await import('../src/lib/discover');
  await mongoose.connect(uri, {
    dbName: `pairzee_perf_test_${process.pid}_${Date.now()}`, monitorCommands: true,
    serverSelectionTimeoutMS: 4000, autoIndex: false,
  });
  const server = createServer(createApp());
  const since = new Date(1000);
  let releaseWrite: () => void = () => {};
  let waitForWrite: Promise<unknown> | undefined;
  try {
    const models = Object.values(mongoose.models);
    await Promise.all(models.map((model) => model.init()));
    const mustSucceed = (err: unknown) => { throw err; };
    await ensureDatabaseIndexes(models, mustSucceed);
    const commands = { createIndexes: 0, listIndexes: 0 };
    mongoose.connection.getClient().on('commandStarted', ({ commandName }) => {
      if (commandName === 'createIndexes' || commandName === 'listIndexes') commands[commandName]++;
    });
    await Promise.all(models.map((model) => model.createIndexes()));
    const old = { ...commands };
    commands.createIndexes = 0;
    commands.listIndexes = 0;
    await ensureDatabaseIndexes(models, mustSucceed);
    assert.equal(commands.createIndexes, 0);
    assert.equal(commands.listIndexes, models.length);
    assert.ok(commands.listIndexes < old.createIndexes);
    t.diagnostic(`Existing-index boot: ${old.createIndexes} createIndexes commands before; ${commands.listIndexes} metadata reads and 0 createIndexes after (${models.length} models).`);

    const [viewer, other] = await User.create(['Viewer', 'Other'].map((name) => ({
      email: `${name.toLowerCase()}@example.test`, name, onboarded: true, lastActiveAt: since,
    })));
    assert.ok(viewer && other);
    const Oid = mongoose.Types.ObjectId;
    const blockCount = 1500;
    await Block.collection.insertMany(Array.from({ length: blockCount }, (_, i) => i % 2
      ? { blocker: viewer._id, blocked: new Oid() }
      : { blocker: new Oid(), blocked: viewer._id }));
    await Block.create({ blocker: other._id, blocked: viewer._id });
    assert.equal((await blockedWith(viewer._id)).length, blockCount + 1);
    assert.equal(await isBlockedBetween(viewer._id, other._id), true);
    assert.equal(await isBlockedBetween(viewer._id, new Oid()), false);
    t.diagnostic(`Targeted block check: ${blockCount + 1} full-list records returned before; at most one _id result after.`);

    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    const address = server.address();
    assert.ok(address && typeof address === 'object');
    const base = `http://127.0.0.1:${address.port}/api`;
    const headers = { Authorization: `Bearer ${signAccessToken(String(viewer._id))}` };
    const request = (path: string, init?: RequestInit) => fetch(`${base}${path}`, {
      ...init, headers: { ...headers, ...init?.headers }, signal: AbortSignal.timeout(3000),
    });

    const gate = new Promise<void>((resolve) => { releaseWrite = resolve; });
    const originalUpdate = User.updateOne.bind(User);
    let writes = 0;
    t.mock.method(User, 'updateOne', (filter: FilterQuery<IUser>,
      update: UpdateQuery<IUser>) => {
      const query = originalUpdate(filter, update);
      if (filter?.lastActiveAt) {
        writes++;
        return { exec: () => (waitForWrite = gate.then(() => query.exec())) };
      }
      return query;
    });
    const rows = await Promise.all(Array.from({ length: 6 }, () => request('/auth/me').then(async (res) => {
      assert.equal(res.status, 200);
      return await res.json() as {user: {id: string}};
    })));
    for (const row of rows) assert.equal(row.user.id, String(viewer._id));
    assert.equal(writes, 1, 'concurrent authenticated loads coalesce pending presence writes');
    assert.equal((await User.findById(viewer._id).lean())?.lastActiveAt.getTime(), since.getTime());
    const newTimestamp = new Date();
    await originalUpdate({ _id: viewer._id }, { $set: { lastActiveAt: newTimestamp } });
    releaseWrite();
    await waitForWrite;
    assert.equal((await User.findById(viewer._id).lean())?.lastActiveAt.getTime(), newTimestamp.getTime(),
      'late HTTP heartbeat cannot overwrite newer presence');
    const denied = await request('/discover/swipe', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ userId: String(other._id), action: 'skip' }),
    });
    assert.equal(denied.status, 404, 'swipe still respects a block from the other user');
    await denied.arrayBuffer();
    const inbox = await request('/notifications');
    assert.deepEqual(await inbox.json(), { items: [], unread: 0 });
    const pairs = await request('/pairs/requests');
    assert.deepEqual(await pairs.json(), { items: [] });
    await User.deleteOne({ _id: viewer._id });
    const removed = await request('/auth/me');
    assert.equal(removed.status, 401, 'valid token does not bypass real account lookup');
    await removed.arrayBuffer();
  } finally {
    releaseWrite();
    await waitForWrite?.catch(() => undefined);
    server.closeAllConnections();
    if (server.listening) await new Promise<void>((resolve) => server.close(() => resolve()));
    await mongoose.connection.dropDatabase().finally(() => mongoose.disconnect());
  }
});
