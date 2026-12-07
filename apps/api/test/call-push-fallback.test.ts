import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import { createServer } from 'node:http';
import type { AddressInfo } from 'node:net';
import test from 'node:test';
import { setTimeout as sleep } from 'node:timers/promises';
import { Server } from 'socket.io';
import { io as connect, type Socket } from 'socket.io-client';

function onceSocket(socket: Socket, event: string): Promise<unknown[]> {
  return new Promise((resolve) => socket.once(event, (...args: unknown[]) => resolve(args)));
}

test('connected callee gets a push unless their visible client confirms this ring', { timeout: 15_000 }, async (t) => {
  const { privateKey } = generateKeyPairSync('rsa', {
    modulusLength: 2048,
    privateKeyEncoding: {type: 'pkcs8', format: 'pem'},
    publicKeyEncoding: {type: 'spki', format: 'pem'},
  });
  const recipientId = '507f1f77bcf86cd799439011';
  Object.assign(process.env, {
    MONGODB_URI: 'mongodb://127.0.0.1:27017/fixture',
    JWT_ACCESS_SECRET: 'test-access-'.padEnd(32, '0'),
    JWT_REFRESH_SECRET: 'test-refresh-'.padEnd(32, '0'),
    WORKER_SHARED_SECRET: 'test-worker-'.padEnd(32, '0'),
    CLOUDINARY_CLOUD_NAME: 'fixture', CLOUDINARY_API_KEY: 'fixture', CLOUDINARY_API_SECRET: 'fixture',
    ENABLE_NATIVE_ANDROID_CALL_V2: 'true',
    NATIVE_ANDROID_CALL_V2_ACCOUNT_IDS: recipientId,
    FIREBASE_SERVICE_ACCOUNT_JSON: JSON.stringify({project_id:'fixture', client_email:'local@example.invalid', private_key:privateKey}),
  });
  const outbound: Array<{data: { callId: string; type?: string; ringOrder?: string }, android: { ttl: string }}> = [];
  t.mock.method(globalThis, 'fetch', async (input: string, init?: RequestInit) => {
    if (input === 'https://oauth2.googleapis.com/token') return Response.json({access_token:'fixture'});
    assert.equal(input, 'https://fcm.googleapis.com/v1/projects/fixture/messages:send');
    const message = JSON.parse(String(init?.body)).message;
    // Mirror FCM's rejection of the reserved data key used by the old call payload.
    if (Object.hasOwn(message.data, 'from')) {
      return Response.json({error:{status:'INVALID_ARGUMENT'}}, {status:400});
    }
    outbound.push(message);
    return Response.json({name:'fixture-only'});
  });
  const { Pair } = await import('../src/models/Pair');
  const { FcmDevice } = await import('../src/models/FcmDevice');
  const device: { _id: string; user: string; token: string; refreshedAt: Date; platform: 'android'; nativeCallUi?: 1 | 2 } = {
    _id:'fixture-device', user:recipientId, token:'fake-device-only', refreshedAt:new Date(), platform:'android',
  };
  t.mock.method(FcmDevice, 'find', () => ({ select: () => ({ sort: () => ({ limit: () => ({ lean: async () => [device] }) }) }) }));
  t.mock.method(FcmDevice, 'exists', async () => ({ _id: device._id }));
  const { User } = await import('../src/models/User');
  const { runPairEndedHooks, setIO } = await import('../src/realtime/bus');
  const { initCalls, registerCalls } = await import('../src/realtime/calls');
  const { userRoom, pairRoom } = await import('../src/realtime/context');
  const pairId = 'push-fixture';
  t.mock.method(Pair, 'findOne', () => ({select: () => ({lean: async () => ({members: ['caller',recipientId]})})}));
  t.mock.method(User, 'findById', (id: string) => ({
    select: () => ({lean: async () => id === recipientId
      ? {name:'Rec', settings:{dnd:false}}
      : {name:'Caller'}}),
  }));

  const http = createServer();
  const io: import('../src/realtime/bus').PairzeeServer = new Server(http);
  setIO(io);
  initCalls();
  io.on('connection', (sock) => {
    const id = String(sock.handshake.auth.userId);
    sock.data.userId = id;
    sock.data.initialPairId = pairId;
    sock.data.ready = Promise.all([sock.join(userRoom(id)), sock.join(pairRoom(pairId))]);
    registerCalls(io, sock);
  });
  const clients: Socket[] = [];
  t.after(async () => {
    runPairEndedHooks(pairId);
    clients.forEach((s) => s.disconnect());
    await io.close();
  });
  await new Promise<void>((ready) => http.listen(0, '127.0.0.1', ready));
  const port = (http.address() as AddressInfo).port;
  const open = async (userId: string) => {
    const s = connect(`http://127.0.0.1:${port}`, {
      auth:{userId}, autoConnect:false, reconnection:false, transports:['websocket'], forceNew:true,
    });
    clients.push(s);
    const connected = onceSocket(s, 'connect');
    s.connect();
    await connected;
    return s;
  };
  const caller = await open('caller');
  const recipient = await open(recipientId);
  const end = async () => {
    const done = onceSocket(caller, 'call:ended');
    caller.emit('call:end');
    await done;
  };
  const invite = async () => {
    const incoming = onceSocket(recipient, 'call:incoming');
    assert.equal((await caller.timeout(2000).emitWithAck('call:invite', {mode:'video'})).ok, true);
    const ring = (await incoming)[0] as { callId: string; mode: string; expiresAt: number; ringOrder: number };
    assert.equal(ring.mode, 'video');
    assert.ok(Number.isSafeInteger(ring.ringOrder));
    assert.ok(Number.isSafeInteger(ring.expiresAt));
    assert.ok(ring.ringOrder < ring.expiresAt);
    assert.ok(ring.expiresAt - ring.ringOrder <= 45_000);
    return ring.callId;
  };

  const first = await invite();
  caller.emit('call:ring-shown', {callId:first}); // Only a callee can confirm.
  recipient.emit('call:ring-shown', {callId:'11111111-2222-4333-8444-555555555555'});
  for (let i=0; i<100 && outbound.length === 0; i++) await sleep(25);
  assert.equal(outbound.length, 1);
  assert.equal(outbound[0]?.data.callId, first);
  assert.ok(Number(outbound[0]?.android.ttl.slice(0, -1)) <= 44);
  await end();

  const second = await invite();
  assert.notEqual(first, second);
  recipient.emit('call:ring-shown', {callId:second});
  await sleep(1700);
  assert.equal(outbound.length, 1, 'visible confirmation suppresses fallback');
  await end();

  await invite();
  await end();
  await sleep(1700);
  assert.equal(outbound.length, 1, 'cancelled ring cannot start a later push');

  const serverRecipient = io.sockets.sockets.get(recipient.id!);
  assert.ok(serverRecipient);
  const offline = new Promise<void>((resolve) => serverRecipient.once('disconnect', () => resolve()));
  recipient.disconnect();
  await offline;
  assert.equal((await caller.timeout(2000).emitWithAck('call:invite', {mode:'audio'})).ok, true);
  for (let i=0; i<100 && outbound.length < 2; i++) await sleep(25);
  assert.equal(outbound.length, 2, 'an offline callee must get an FCM-valid call push');
  await end();

  device.nativeCallUi = 2;
  assert.equal((await caller.timeout(2000).emitWithAck('call:invite', {mode:'audio'})).ok, true);
  for (let i=0; i<100 && outbound.length < 3; i++) await sleep(25);
  const ring = outbound[2];
  assert.equal(ring?.data.type, 'native_call_ring_v2');
  await end();
  for (let i=0; i<100 && outbound.length < 4; i++) await sleep(25);
  assert.equal(outbound[3]?.data.type, 'native_call_dismiss_v2');
  assert.equal(outbound[3]?.data.callId, ring?.data.callId, 'dismiss must target the same ring');
  assert.match(ring?.data.ringOrder ?? '', /^\d+$/);
  assert.equal(outbound[3]?.data.ringOrder, ring?.data.ringOrder, 'ring and dismiss must share the authoritative order');
  assert.equal((await caller.timeout(2000).emitWithAck('call:invite', {mode:'audio'})).ok, true);
  for (let i=0; i<100 && outbound.length < 5; i++) await sleep(25);
  assert.ok(Number(outbound[4]?.data.ringOrder) > Number(ring?.data.ringOrder), 'an immediate redial has a higher order');
  await end();


  const currentRecipient = await open(recipientId);
  const nextIncoming = onceSocket(currentRecipient, 'call:incoming');
  assert.equal((await caller.timeout(2000).emitWithAck('call:invite', {mode:'audio'})).ok, true);
  const currentId = ((await nextIncoming)[0] as {callId:string}).callId;
  assert.notEqual(currentId, ring?.data.callId);
  const respond = (socket: Socket, callId: string, answer: boolean) =>
    socket.timeout(2000).emitWithAck('call:respond-native', {callId, answer});
  assert.equal((await respond(currentRecipient, ring!.data.callId, false)).ok, false, 'stale decline cannot end a new call');
  assert.equal((await respond(caller,currentId,true)).ok,false,'caller cannot accept on behalf of callee');
  const rejected = onceSocket(caller, 'call:ended');
  assert.equal((await respond(currentRecipient,currentId,false)).ok,true);
  assert.equal((await rejected as [{reason?:string}])[0].reason,'declined');

  const next = onceSocket(currentRecipient, 'call:incoming');
  assert.equal((await caller.timeout(2000).emitWithAck('call:invite', {mode:'video'})).ok, true);
  const newestId = ((await next)[0] as {callId:string}).callId;
  const accepted = onceSocket(caller,'call:accepted');
  assert.equal((await respond(currentRecipient,newestId,true)).ok,true);
  await accepted;
  assert.equal((await respond(currentRecipient,newestId,true)).ok,false,'duplicate answer cannot change an active call');
  await end();
});
