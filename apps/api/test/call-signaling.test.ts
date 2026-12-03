import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import type { AddressInfo } from 'node:net';
import { test } from 'node:test';
import { setTimeout as sleep } from 'node:timers/promises';
import { Server } from 'socket.io';
import { io as connect, type Socket } from 'socket.io-client';

const pairId = 'test-call-pair';

function onceEvent(socket: Socket, event: string): Promise<unknown> {
  return new Promise((resolve, reject) => {
    const listener = (payload: unknown) => {
      clearTimeout(timer);
      resolve(payload);
    };
    const timer = setTimeout(() => {
      socket.off(event, listener);
      reject(new Error(`Timed out waiting for ${event}`));
    }, 3_000);
    socket.once(event, listener);
  });
}

test('call socket lifecycle: crossed invitations, reconnect ring, SDP, media and hangup', async (t) => {
  // Start the socket transport without external databases, media or credentials.
  process.env.MONGODB_URI ??= 'mongodb://127.0.0.1:27017/pairzee-test';
  process.env.JWT_ACCESS_SECRET ??= 'test-access-'.padEnd(32, '0');
  process.env.JWT_REFRESH_SECRET ??= 'test-refresh-'.padEnd(32, '0');
  process.env.WORKER_SHARED_SECRET ??= 'test-worker-'.padEnd(32, '0');
  process.env.CLOUDINARY_CLOUD_NAME ??= 'pairzee-test';
  process.env.CLOUDINARY_API_KEY ??= 'pairzee-test';
  process.env.CLOUDINARY_API_SECRET ??= 'pairzee-test';

  const { Pair } = await import('../src/models/Pair');
  const { runPairEndedHooks, setIO } = await import('../src/realtime/bus');
  const { initCalls, registerCalls } = await import('../src/realtime/calls');
  const { userRoom, pairRoom } = await import('../src/realtime/context');
  let queried = 0;
  let bothInvitations!: () => void;
  const invitationBarrier = new Promise<void>((resolve) => { bothInvitations = resolve; });
  t.mock.method(Pair, 'findOne', () => ({
    select: () => ({
      lean: async () => {
        if (++queried === 2) bothInvitations();
        await invitationBarrier;
        return { members: ['alice', 'bob'] };
      },
    }),
  }));

  const http = createServer();
  const io: import('../src/realtime/bus').PairzeeServer = new Server(http);
  setIO(io);
  initCalls();
  io.on('connection', (socket) => {
    const userId = String(socket.handshake.auth.userId);
    const initialPairId = userId === 'outside' ? null : pairId;
    socket.data.userId = userId;
    socket.data.initialPairId = initialPairId;
    socket.data.ready = Promise.all([
      socket.join(userRoom(userId)),
      initialPairId ? socket.join(pairRoom(initialPairId)) : undefined,
    ]);
    registerCalls(io, socket);
  });
  const clients: Socket[] = [];
  t.after(async () => {
    runPairEndedHooks(pairId);
    for (const socket of clients) socket.disconnect();
    await io.close();
  });
  await new Promise<void>((resolve) => http.listen(0, '127.0.0.1', resolve));
  const { port } = http.address() as AddressInfo;

  function client(userId: string): Socket {
    const socket = connect(`http://127.0.0.1:${port}`, {
      auth: { userId },
      autoConnect: false,
      reconnection: false,
      transports: ['websocket'],
      forceNew: true,
    });
    clients.push(socket);
    return socket;
  }
  async function start(socket: Socket) {
    const ready = onceEvent(socket, 'connect');
    socket.connect();
    await ready;
  }

  const peers = [client('alice'), client('bob')];
  const users = ['alice', 'bob'];
  const outside = client('outside');
  await Promise.all([...peers, outside].map(start));
  const crossed = await Promise.all(peers.map((peer) => peer.timeout(2_000).emitWithAck('call:invite', { mode: 'audio' })));
  assert.equal(crossed.filter((result) => result.ok).length, 1, 'one invite claims the pair');
  const callerIndex = crossed.findIndex((result) => result.ok === true);
  assert.deepEqual(crossed[1 - callerIndex], { ok: false, error: 'A call is already in progress' });
  const caller = peers[callerIndex]!;
  let callee = peers[1 - callerIndex]!;
  const callerId = users[callerIndex]!;
  const calleeId = users[1 - callerIndex]!;

  const signals: unknown[] = [];
  callee.on('call:signal', (data) => signals.push(data));
  caller.emit('call:signal', { kind: 'offer', sdp: 'premature' });
  assert.equal((await caller.timeout(2_000).emitWithAck('call:accept')).ok, false);
  assert.equal((await outside.timeout(2_000).emitWithAck('call:accept')).ok, false);
  await sleep(30);
  assert.deepEqual(signals, [], 'signaling is not relayed during ringing');

  callee.disconnect();
  callee = client(calleeId);
  const replay = onceEvent(callee, 'call:incoming');
  await start(callee);
  const ring = await replay as { mode: string; from: string; callId: string };
  assert.equal(ring.mode, 'audio');
  assert.equal(ring.from, callerId);
  assert.match(ring.callId, /^[a-f0-9-]{36}$/);
  callee.emit('call:ring-shown', { callId: ring.callId });

  const acceptNotice = onceEvent(caller, 'call:accepted');
  const offer = { kind: 'offer', sdp: 'fixture-offer' };
  const receivedOffer = onceEvent(callee, 'call:signal');
  caller.once('call:accepted', () => caller.emit('call:signal', offer));
  assert.deepEqual(await callee.timeout(2_000).emitWithAck('call:accept'), { ok: true });
  await acceptNotice;
  assert.deepEqual(await receivedOffer, offer);
  assert.equal((await callee.timeout(2_000).emitWithAck('call:accept')).ok, false);

  const answer = { kind: 'answer', sdp: 'fixture-answer' };
  const receivedAnswer = onceEvent(caller, 'call:signal');
  callee.emit('call:signal', answer);
  assert.deepEqual(await receivedAnswer, answer);
  const media = { audio: true, video: false };
  const receivedMedia = onceEvent(caller, 'call:media');
  callee.emit('call:media', media);
  assert.deepEqual(await receivedMedia, media);

  // The Web client can add a screen-share track as the callee and renegotiate.
  const reverseOffer = { kind: 'offer', sdp: 'fixture-renegotiation' };
  const receivedReverseOffer = onceEvent(caller, 'call:signal');
  callee.emit('call:signal', reverseOffer);
  assert.deepEqual(await receivedReverseOffer, reverseOffer);

  callee.disconnect();
  callee = client(calleeId);
  await start(callee);
  const restart = onceEvent(caller, 'call:signal');
  callee.emit('call:signal', { kind: 'restart' });
  assert.deepEqual(await restart, { kind: 'restart' });

  const ended = [onceEvent(caller, 'call:ended'), onceEvent(callee, 'call:ended')];
  callee.emit('call:end');
  const outcome = await Promise.all(ended);
  assert.deepEqual(outcome[0], outcome[1]);
  assert.match(JSON.stringify(outcome[0]), /"reason":"ended"/);
  assert.equal((await callee.timeout(2_000).emitWithAck('call:accept')).ok, false);
});
