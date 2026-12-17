import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { once } from 'node:events';
import { createServer } from 'node:http';
import test from 'node:test';
import { setTimeout as delay } from 'node:timers/promises';
import mongoose from 'mongoose';
import { Server } from 'socket.io';
import { io as client, type Socket } from 'socket.io-client';

const mongo = process.env.PAIRZEE_TEST_MONGO;
test('carrier hold is active-call scoped, resumes, and never reaches legacy sockets',
  { skip: !mongo, timeout: 15_000 }, async () => {
    Object.assign(process.env, {
      NODE_ENV: 'test', MONGODB_URI: mongo, DISABLE_WEB_PUSH: 'true',
      JWT_ACCESS_SECRET: 'test-jwt-access-00000000000000000000000000',
      JWT_REFRESH_SECRET: 'test-jwt-refresh-000000000000000000000000',
      WORKER_SHARED_SECRET: 'test-worker-000000000000000000000000000',
      CLOUDINARY_CLOUD_NAME: 'fixture', CLOUDINARY_API_KEY: 'fixture',
      CLOUDINARY_API_SECRET: 'fixture',
    });
    const { registerCalls } = await import('../src/realtime/calls');
    const { setIO } = await import('../src/realtime/bus');
    const { Pair } = await import('../src/models/Pair');
    await mongoose.connect(mongo!, { dbName: 'pairzee_hold_' + process.pid });
    const ids = [new mongoose.Types.ObjectId(), new mongoose.Types.ObjectId()];
    const pair = await Pair.create({ members: ids });
    const http = createServer();
    const io = new Server(http);
    setIO(io as Parameters<typeof setIO>[0]);
    io.on('connection', (socket) => {
      const who = socket.handshake.auth.who === 0 ? 0 : 1;
      const userId = String(ids[who]);
      socket.data.userId = userId;
      socket.data.initialPairId = String(pair._id);
      socket.data.ready = Promise.resolve(
        socket.join(['user:' + userId, 'pair:' + pair._id]),
      );
      registerCalls(io as Parameters<typeof registerCalls>[0],
        socket as Parameters<typeof registerCalls>[1]);
    });
    const listening = once(http, 'listening');
    http.listen(0, '127.0.0.1');
    await listening;
    const address = http.address();
    assert.ok(address && typeof address !== 'string');
    const port = address.port;
    const sockets: Socket[] = [];
    async function connect(who: number) {
      const socket = client('http://127.0.0.1:' + port, {
        auth: { who }, forceNew: true, reconnection: false,
      });
      sockets.push(socket);
      await new Promise<void>((resolve, reject) => {
        socket.once('connect', resolve);
        socket.once('connect_error', reject);
      });
      return socket;
    }
    const next = (socket: Socket, name: string) => new Promise<unknown>((resolve, reject) => {
      const handle = setTimeout(() => {
        socket.off(name, receive);
        reject(new Error('Timed out waiting for ' + name));
      }, 2_000);
      function receive(value: unknown) {
        clearTimeout(handle);
        resolve(value);
      }
      socket.once(name, receive);
    });
    try {
      const a = await connect(0);
      const b = await connect(1);
      const legacy = await connect(1);
      let legacyHoldEvents = 0;
      let partnerTransitions = 0;
      legacy.on('call:hold', () => legacyHoldEvents++);
      const ringing = next(b, 'call:incoming');
      const invite = await a.timeout(2000).emitWithAck('call:invite', { mode: 'audio' });
      assert.equal(invite.ok, true);
      const callId = invite.data.callId as string;
      assert.equal((await ringing as {callId: string}).callId, callId);
      assert.equal((await b.timeout(2000).emitWithAck('call:accept')).ok, true);

      const initialB = next(b, 'call:hold');
      b.emit('call:hold', { callId, systemHold: false });
      assert.deepEqual(await initialB, { callId, systemHold: false });
      b.on('call:hold', () => partnerTransitions++);

      const falseId = randomUUID();
      a.emit('call:hold', { callId: falseId, systemHold: true });
      await delay(90);
      assert.equal(partnerTransitions, 0);

      const held = next(b, 'call:hold');
      const initialA = next(a, 'call:hold');
      a.emit('call:hold', { callId, systemHold: true });
      assert.deepEqual(await held, { callId, systemHold: true });
      assert.deepEqual(await initialA, { callId, systemHold: false });
      const rejoined = await connect(1);
      const restore = next(rejoined, 'call:hold');
      rejoined.emit('call:hold', { callId, systemHold: false });
      assert.deepEqual(await restore, { callId, systemHold: true });

      const resumed = next(b, 'call:hold');
      a.emit('call:hold', { callId, systemHold: false });
      assert.deepEqual(await resumed, { callId, systemHold: false });
      const media = next(legacy, 'call:media');
      a.emit('call:media', { audio: true, video: false });
      assert.deepEqual(await media, { audio: true, video: false });
      assert.equal(legacyHoldEvents, 0);
      const ended = next(b, 'call:ended');
      a.emit('call:end');
      assert.equal((await ended as {reason: string}).reason, 'ended');
    } finally {
      for (const socket of sockets) socket.close();
      await new Promise<void>(resolve => { io.close(() => resolve()); });
      await mongoose.connection.dropDatabase();
      await mongoose.disconnect();
    }
  });
