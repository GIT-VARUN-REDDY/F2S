import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createServer } from 'node:http';
import test from 'node:test';
import { Types } from 'mongoose';
import { Server } from 'socket.io';
import { io as connect, type Socket } from 'socket.io-client';

function nextEvent(socket: Socket, event: string): Promise<unknown> {
  return new Promise((resolve, reject) => {
    const listener = (data: unknown) => {
      clearTimeout(timer);
      resolve(data);
    };
    const timer = setTimeout(() => {
      socket.off(event, listener);
      reject(new Error('Missing event: ' + event));
    }, 3000);
    socket.once(event, listener);
  });
}

test('authenticated profile mood validates, saves and reaches only its pair room', async (t) => {
  Object.assign(process.env, {
    NODE_ENV: 'test', LOG_LEVEL: 'silent', REDIS_URL: '',
    MONGODB_URI: 'mongodb://127.0.0.1:27017/pairzee_mood_test',
    CLOUDINARY_CLOUD_NAME: 'test', CLOUDINARY_API_KEY: 'test', CLOUDINARY_API_SECRET: 'test',
    JWT_ACCESS_SECRET: 'fixture-mood-access-secret-never-deploy',
    JWT_REFRESH_SECRET: 'fixture-mood-refresh-secret-never-deploy',
    WORKER_SHARED_SECRET: 'fixture-mood-worker-secret-never-deploy',
  });
  const { createApp } = await import('../src/app');
  const { User } = await import('../src/models/User');
  const { signAccessToken } = await import('../src/lib/tokens');
  const { setIO } = await import('../src/realtime/bus');
  const pairId = new Types.ObjectId();
  const account = new User({
    email: 'mood@example.test', name: 'Mochi', pairId, lastActiveAt: new Date(),
  });
  const saved: Array<string | null> = [];
  t.mock.method(User, 'findById', () => ({ select: async () => account }));
  t.mock.method(account, 'save', async () => {
    // The real Mongoose enum is still exercised without a running database.
    await account.validate();
    saved.push(account.mood ?? null);
    return account;
  });

  const http = createServer(createApp());
  const io: import('../src/realtime/bus').PairzeeServer = new Server(http);
  setIO(io);
  io.on('connection', (socket) => {
    const member = socket.handshake.auth.member === true;
    void socket.join('pair:' + (member ? pairId.toString() : 'different-pair'));
    socket.emit('presence:update', { userId: 'ready', online: true });
  });
  const clients: Socket[] = [];
  t.after(async () => {
    for (const client of clients) client.disconnect();
    await io.close();
  });
  http.listen(0, '127.0.0.1');
  await once(http, 'listening');
  const address = http.address();
  assert.ok(address && typeof address === 'object');
  const origin = 'http://127.0.0.1:' + address.port;
  async function client(member: boolean) {
    const socket = connect(origin, {
      transports: ['websocket'], autoConnect: false, forceNew: true,
      reconnection: false, auth: { member },
    });
    clients.push(socket);
    const ready = nextEvent(socket, 'presence:update');
    socket.connect();
    await ready;
    return socket;
  }
  const [partner, outsider] = await Promise.all([client(true), client(false)]);
  const outsideEvents: unknown[] = [];
  outsider.on('partner:mood', (event) => outsideEvents.push(event));
  const token = signAccessToken(account.id);
  const patch = (mood: unknown, authorized = true) => fetch(origin + '/api/profile/mood', {
    method: 'PATCH',
    headers: {
      'Content-Type': 'application/json', 'X-Client-Platform': 'mobile',
      ...(authorized ? { Authorization: 'Bearer ' + token } : {}),
    },
    body: JSON.stringify({ mood }),
  });
  assert.equal((await patch('happy', false)).status, 401);
  assert.equal((await patch('not-a-mood')).ok, false);
  for (const mood of ['happy', 'sad', 'play', null]) {
    const received = nextEvent(partner, 'partner:mood');
    const result = await patch(mood);
    assert.equal(result.status, 200);
    const body = await result.json() as { user: { mood: string | null } };
    assert.equal(body.user.mood, mood);
    assert.deepEqual(await received, { userId: account.id, mood });
  }
  assert.deepEqual(saved, ['happy', 'sad', 'play', null]);
  assert.deepEqual(outsideEvents, []);
});
