import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import type { AddressInfo } from 'node:net';
import { test } from 'node:test';
import { setTimeout as sleep } from 'node:timers/promises';
import { Server } from 'socket.io';
import { io as connect, type Socket } from 'socket.io-client';

const VIDEO = 'M7lc1UVf-VE';
const SECOND = 'dQw4w9WgXcQ';
const PAIR = 'test-watch-pair';

function once(socket: Socket, event: string): Promise<any> {
  return new Promise((resolve, reject) => {
    const listener = (data: unknown) => {
      clearTimeout(timer);
      resolve(data);
    };
    const timer = setTimeout(() => {
      socket.off(event, listener);
      reject(new Error('Missing socket event ' + event));
    }, 3_000);
    socket.once(event, listener);
  });
}

test('two Watch Together members share a timeline, and reconnect with the same state', async (t) => {
  process.env.MONGODB_URI ??= 'mongodb://127.0.0.1:27017/pairzee-test';
  process.env.JWT_ACCESS_SECRET ??= 'test-access-'.padEnd(32, '0');
  process.env.JWT_REFRESH_SECRET ??= 'test-refresh-'.padEnd(32, '0');
  process.env.WORKER_SHARED_SECRET ??= 'test-worker-'.padEnd(32, '0');
  process.env.CLOUDINARY_CLOUD_NAME ??= 'pairzee-test';
  process.env.CLOUDINARY_API_KEY ??= 'pairzee-test';
  process.env.CLOUDINARY_API_SECRET ??= 'pairzee-test';
  const { Pair } = await import('../src/models/Pair');
  const { initShared, registerShared, positionNow } = await import('../src/realtime/shared');
  const { runPairEndedHooks, setIO } = await import('../src/realtime/bus');

  // Use real WebSocket connections and room broadcasts. Stub only the database
  // lookup; these two users are the authorized members of the test pair.
  t.mock.method(Pair, 'findOne', () => ({
    select: () => ({ lean: async () => ({ members: ['alice', 'bob'] }) }),
  }));
  const http = createServer();
  const io: import('../src/realtime/bus').PairzeeServer = new Server(http);
  setIO(io);
  initShared();
  io.on('connection', (socket) => {
    const user = String(socket.handshake.auth.user);
    const id = user === 'outside' ? null : PAIR;
    socket.data.userId = user;
    socket.data.initialPairId = id;
    socket.data.ready = Promise.all([
      socket.join('user:' + user),
      id && socket.join('pair:' + id),
    ]);
    registerShared(socket);
  });
  const clients: Socket[] = [];
  t.after(async () => {
    runPairEndedHooks(PAIR);
    for (const socket of clients) socket.disconnect();
    await io.close();
  });
  await new Promise<void>((resolve) => http.listen(0, '127.0.0.1', resolve));
  const port = (http.address() as AddressInfo).port;
  async function client(user: string) {
    const socket = connect('http://127.0.0.1:' + port, {
      auth: { user }, autoConnect: false, reconnection: false,
      transports: ['websocket'], forceNew: true,
    });
    clients.push(socket);
    const connected = once(socket, 'connect');
    socket.connect();
    await connected;
    return socket;
  }
  const [alice, bob, outside] = await Promise.all(['alice', 'bob', 'outside'].map(client));
  const ask = (socket: Socket, event: string, ...args: unknown[]) =>
    socket.timeout(2_000).emitWithAck(event, ...args);
  assert.deepEqual(await ask(outside, 'watch:load', { videoId: VIDEO }), { ok: false, error: 'You need a pair' });
  assert.equal((await ask(alice, 'watch:sync')).data.videoId, null);
  assert.equal((await ask(bob, 'watch:sync', null)).data.videoId, null);
  assert.equal((await ask(alice, 'watch:load', { videoId: 'https://example.test/invalid' })).ok, false);

  let outsiderReceived = false;
  outside.on('watch:state', () => { outsiderReceived = true; });
  const bobLoaded = once(bob, 'watch:state');
  // Original Android wire format still interoperates.
  const loaded = await ask(alice, 'watch:load', { url: 'https://youtu.be/' + VIDEO });
  assert.equal(loaded.ok, true);
  assert.deepEqual(await bobLoaded, loaded.data);
  assert.equal(loaded.data.videoId, VIDEO);
  assert.equal(loaded.data.playing, true);
  assert.equal(loaded.data.position, 0);
  assert.equal(loaded.data.by, 'alice');
  assert.equal(positionNow(loaded.data, loaded.data.updatedAt + 1_500), 1.5);
  assert.equal(positionNow(loaded.data, loaded.data.updatedAt - 100), 0);
  await sleep(20);

  const alicePaused = once(alice, 'watch:state');
  const paused = await ask(bob, 'watch:pause', { videoId: VIDEO });
  assert.deepEqual(await alicePaused, paused.data);
  assert.equal(paused.data.playing, false);
  assert.ok(paused.data.position > 0);
  assert.equal(positionNow(paused.data, paused.data.updatedAt + 5000), paused.data.position);
  assert.equal((await ask(bob, 'watch:seek', { videoId: VIDEO, position: -1 })).ok, false);
  assert.equal((await ask(bob, 'watch:seek', { videoId: VIDEO })).ok, false);

  const receivedSeek = once(bob, 'watch:state');
  const seek = await ask(alice, 'watch:seek', { videoId: VIDEO, position: 33.25 });
  assert.deepEqual(await receivedSeek, seek.data);
  assert.equal(seek.data.position, 33.25);
  assert.equal(seek.data.playing, false);
  const resumed = await ask(alice, 'watch:play', { videoId: VIDEO });
  assert.equal(resumed.data.playing, true);
  assert.equal(resumed.data.position, 33.25);
  assert.ok(resumed.data.updatedAt > seek.data.updatedAt);

  bob.disconnect();
  const bobAgain = await client('bob');
  const synced = await ask(bobAgain, 'watch:sync');
  assert.equal(synced.data.updatedAt, resumed.data.updatedAt);
  assert.equal(synced.data.videoId, VIDEO);
  assert.ok(synced.data.serverTime >= resumed.data.serverTime);

  const newer = await ask(alice, 'watch:load', { videoId: SECOND });
  assert.equal(newer.data.videoId, SECOND);
  assert.ok(newer.data.updatedAt > resumed.data.updatedAt);
  assert.equal((await ask(bobAgain, 'watch:pause', { videoId: VIDEO })).ok, false);
  assert.equal((await ask(bobAgain, 'watch:sync')).data.videoId, SECOND);
  assert.equal(outsiderReceived, false);

  // Watch is not announced merely because the shared timeline exists.
  const aliceSecond = await client('alice');
  const wrong: unknown[] = [];
  for (const target of [alice, aliceSecond, outside]) {
    target.on('pair:live-activity', (event) => wrong.push(event));
  }
  const events: unknown[] = [];
  bobAgain.on('pair:live-activity', (event) => events.push(event));
  const watchActivity = { pairId: PAIR, videoId: SECOND, active: true };
  outside.emit('watch:activity', watchActivity);
  alice.emit('watch:activity', { ...watchActivity, pairId: 'old-pair' });
  alice.emit('watch:activity', { ...watchActivity, videoId: VIDEO });
  await sleep(40);
  assert.deepEqual(events, []);
  const watchLive = once(bobAgain, 'pair:live-activity');
  alice.emit('watch:activity', watchActivity);
  const playing = await watchLive;
  assert.deepEqual(playing, { pairId: PAIR, from: 'alice', source: playing.source, kind: 'watch', active: true });
  assert.equal(typeof playing.source, 'string');
  const watchIdle = once(bobAgain, 'pair:live-activity');
  alice.emit('watch:activity', { ...watchActivity, active: false });
  assert.deepEqual(await watchIdle, { ...playing, active: false });

  const drawLive = once(bobAgain, 'pair:live-activity');
  alice.emit('board:stroke', { id: 'line', color: '#ee4a73', size: 5, points: [[.1, .1]], done: false });
  assert.deepEqual(await drawLive, { ...playing, kind: 'draw' });
  alice.emit('board:stroke', { id: 'line', color: '#ee4a73', size: 5, points: [[.2, .2]], done: true });
  assert.equal((await ask(bobAgain, 'board:sync')).ok, true);
  await sleep(40);
  assert.equal(events.length, 3); // second stroke didn't add an activity pulse
  assert.deepEqual(wrong, []);    // no outside or same-account delivery

  runPairEndedHooks(PAIR);
  assert.equal((await ask(bobAgain, 'watch:sync')).data.videoId, null);
});
