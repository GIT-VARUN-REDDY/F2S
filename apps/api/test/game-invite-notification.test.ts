import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import type { AddressInfo } from 'node:net';
import { setTimeout as delay } from 'node:timers/promises';
import { test } from 'node:test';
import { Server } from 'socket.io';
import { io as connect, type Socket } from 'socket.io-client';

function nextEvent(socket: Socket, event: string): Promise<any> {
  return new Promise((resolve, reject) => {
    const listener = (payload: unknown) => {
      clearTimeout(timer);
      resolve(payload);
    };
    const timer = setTimeout(() => {
      socket.off(event, listener);
      reject(new Error('Missing ' + event));
    }, 3_000);
    socket.once(event, listener);
  });
}

test('game invite notifications are scoped and a stale action cannot accept a replacement', async (t) => {
  process.env.MONGODB_URI ??= 'mongodb://127.0.0.1:27017/pairzee-test';
  process.env.JWT_ACCESS_SECRET ??= 'test-access-'.padEnd(32, '0');
  process.env.JWT_REFRESH_SECRET ??= 'test-refresh-'.padEnd(32, '0');
  process.env.WORKER_SHARED_SECRET ??= 'test-worker-'.padEnd(32, '0');
  process.env.CLOUDINARY_CLOUD_NAME ??= 'pairzee-test';
  process.env.CLOUDINARY_API_KEY ??= 'pairzee-test';
  process.env.CLOUDINARY_API_SECRET ??= 'pairzee-test';

  const { Pair } = await import('../src/models/Pair');
  const { User } = await import('../src/models/User');
  const { Notification } = await import('../src/models/Content');
  const { setIO, runPairEndedHooks } = await import('../src/realtime/bus');
  const { pairRoom, userRoom } = await import('../src/realtime/context');
  const { registerGames, initGames } = await import('../src/realtime/games');
  const pairId = 'notification-test-pair';
  const stored: any[] = [];
  t.mock.method(Pair, 'findOne', () => ({
    select: () => ({ lean: async () => ({ members: ['alice', 'bob'] }) }),
  }));
  t.mock.method(User, 'findById', () => ({
    select: () => ({ lean: async () => null }),
  }));
  t.mock.method(Notification, 'create', async (row: any) => {
    stored.push(row);
    return { toObject: () => ({ ...row, _id: stored.length, createdAt: new Date() }) };
  });

  const http = createServer();
  const io: import('../src/realtime/bus').PairzeeServer = new Server(http);
  setIO(io);
  initGames();
  io.on('connection', (socket) => {
    const id = String(socket.handshake.auth.userId);
    socket.data.userId = id;
    socket.data.initialPairId = pairId;
    socket.data.ready = Promise.all([
      socket.join(userRoom(id)),
      id !== 'outside' ? socket.join(pairRoom(pairId)) : undefined,
    ]);
    registerGames(socket);
  });
  const peers: Socket[] = [];
  t.after(async () => {
    runPairEndedHooks(pairId);
    for (const peer of peers) peer.disconnect();
    await io.close();
  });
  await new Promise<void>((resolve) => http.listen(0, '127.0.0.1', resolve));
  const { port } = http.address() as AddressInfo;
  async function start(userId: string) {
    const socket = connect('http://127.0.0.1:' + port, {
      auth: { userId }, autoConnect: false, reconnection: false,
      transports: ['websocket'], forceNew: true,
    });
    peers.push(socket);
    const linked = nextEvent(socket, 'connect');
    socket.connect();
    await linked;
    return socket;
  }
  const [sender, receiver, outsider] = await Promise.all([
    start('alice'), start('bob'), start('outside'),
  ]);
  const outsideNotices: unknown[] = [];
  const senderNotices: unknown[] = [];
  outsider.on('notification:new', (n) => outsideNotices.push(n));
  sender.on('notification:new', (n) => senderNotices.push(n));
  const ack = (socket: Socket, event: string, body?: unknown) =>
    body === undefined
      ? socket.timeout(2_000).emitWithAck(event)
      : socket.timeout(2_000).emitWithAck(event, body);
  async function invite() {
    const notice = nextEvent(receiver, 'notification:new');
    const realtime = nextEvent(receiver, 'game:invite');
    assert.equal((await ack(sender, 'game:invite', { game: 'chess' })).ok, true);
    const [n, live] = await Promise.all([notice, realtime]);
    assert.equal(n.type, 'game_invite');
    assert.equal(n.data.game, 'chess');
    assert.equal(n.data.pairId, pairId);
    assert.ok(n.data.expiresAt > Date.now());
    assert.equal(n.data.inviteId, live.inviteId);
    assert.equal((await ack(receiver, 'game:sync')).data.invite.inviteId, live.inviteId);
    return live.inviteId as string;
  }
  const retired = await ack(sender, 'game:invite', { game: 'pong' });
  assert.equal(retired.ok, false);
  assert.equal(retired.error, 'Unknown game');
  assert.equal((await ack(receiver, 'game:sync')).data.invite, null);
  assert.equal(stored.length, 0);
  const first = await invite();
  assert.equal((await ack(sender, 'game:invite', { game: 'chess' })).ok, false);
  assert.equal(stored.length, 1);
  assert.equal((await ack(receiver, 'game:respond', { accept: false, inviteId: first })).ok, true);
  const second = await invite();
  assert.notEqual(first, second);
  assert.equal((await ack(receiver, 'game:respond', { accept: true, inviteId: first })).ok, false);
  assert.equal((await ack(outsider, 'game:respond', { accept: true, inviteId: second })).ok, false);
  const active = await ack(receiver, 'game:sync');
  assert.equal(active.data.session, null);
  assert.equal(active.data.invite.inviteId, second);
  assert.equal((await ack(receiver, 'game:respond', { accept: true, inviteId: second })).ok, true);
  const accepted = await ack(receiver, 'game:sync');
  assert.equal(accepted.data.invite, null);
  assert.equal(accepted.data.session.type, 'chess');
  await delay(20);
  assert.deepEqual(stored.map((row) => row.user), ['bob', 'bob']);
  assert.deepEqual(outsideNotices, []);
  assert.deepEqual(senderNotices, []);
});
