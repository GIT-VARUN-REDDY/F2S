import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import { once } from 'node:events';
import { setTimeout as sleep } from 'node:timers/promises';
import { createServer } from 'node:http';
import test from 'node:test';
import mongoose from 'mongoose';
import { io as connect, type Socket } from 'socket.io-client';

const uri = process.env.PAIRZEE_TEST_MONGO;
function event(socket: Socket, name: string, match: (value: any) => boolean = () => true): Promise<any> {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => {
      socket.off(name, receive);
      reject(new Error(`Timed out waiting for ${name}`));
    }, 6_000);
    function receive(value: any) {
      if (!match(value)) return;
      clearTimeout(timer);
      socket.off(name, receive);
      resolve(value);
    }
    socket.on(name, receive);
  });
}
const ack = (socket: Socket, name: string, ...args: unknown[]) =>
  socket.timeout(5_000).emitWithAck(name, ...args);

test('production queue and push: closed recipient, stale socket, retries, encryption, roles and invite TTL', { skip: !uri, timeout: 25000 }, async (t) => {
  assert.ok(uri);
  const local = new URL(uri);
  assert.equal(local.protocol, 'mongodb:');
  assert.equal(local.hostname, '127.0.0.1', 'Run only against a disposable localhost database');
  const dbName = `pairzee_chat_test_${process.pid}_${Date.now()}`;
  Object.assign(process.env, {
    NODE_ENV: 'production', LOG_LEVEL: 'silent', MONGODB_URI: uri,
    CLOUDINARY_CLOUD_NAME: 'test', CLOUDINARY_API_KEY: 'test', CLOUDINARY_API_SECRET: 'test',
    JWT_ACCESS_SECRET: 'fixture-only-access-secret-never-deploy',
    JWT_REFRESH_SECRET: 'fixture-only-refresh-secret-never-deploy',
    WORKER_SHARED_SECRET: 'fixture-only-worker-secret-never-deploy',
    REDIS_URL: '', CHAT_DELIVERY_PREVIEW: 'false', CHAT_OFFLINE_DELIVERY: 'true',
    CHAT_OFFLINE_QUEUE_KEY: Buffer.alloc(32, 41).toString('base64'),
    DISABLE_WEB_PUSH: 'true',
  });
  const { privateKey } = generateKeyPairSync('rsa', {
    modulusLength: 2048,
    privateKeyEncoding: {type: 'pkcs8', format: 'pem'},
    publicKeyEncoding: {type: 'spki', format: 'pem'},
  });
  process.env.FIREBASE_SERVICE_ACCOUNT_JSON = JSON.stringify({
    project_id:'fixture', client_email:'local@example.invalid', private_key:privateKey,
  });
  const actualFetch = globalThis.fetch;
  const outbound: any[] = [];
  t.mock.method(globalThis, 'fetch', async (input: string, init?: RequestInit) => {
    if (input === 'https://oauth2.googleapis.com/token') return Response.json({access_token:'fixture'});
    if (input === 'https://fcm.googleapis.com/v1/projects/fixture/messages:send') {
      outbound.push(JSON.parse(String(init?.body)).message);
      return Response.json({name:'fixture-only'});
    }
    assert.ok(input.startsWith('http://127.0.0.1:'));
    return actualFetch(input, init);
  });
  const { createApp } = await import('../src/app');
  const { initRealtime } = await import('../src/realtime');
  const { signAccessToken } = await import('../src/lib/tokens');
  const { User } = await import('../src/models/User');
  await mongoose.connect(uri, { dbName, serverSelectionTimeoutMS: 4000 });
  const server = createServer(createApp());
  const realtime = await initRealtime(server);
  const sockets: Socket[] = [];
  try {
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    const address = server.address();
    assert.ok(address && typeof address === 'object');
    const origin = `http://127.0.0.1:${address.port}`;
    const users = await User.create([
      { email: 'ari@example.test', name: 'Ari', onboarded: true },
      { email: 'nila@example.test', name: 'Nila', onboarded: true },
    ]);
    const ids = users.map((u) => String(u._id));
    const request = async (player: number, path: string, method = 'GET', body?: object): Promise<any> => {
      const response = await fetch(`${origin}/api${path}`, {
        method,
        headers: {
          Authorization: `Bearer ${signAccessToken(ids[player]!)}`,
          'X-Client-Platform': 'mobile', 'Content-Type': 'application/json',
        },
        ...(body ? { body: JSON.stringify(body) } : {}),
      });
      const json = await response.json();
      assert.ok(response.ok, `HTTP ${response.status} ${path}: ${JSON.stringify(json)}`);
      return json;
    };
    async function openSocket(player: number) {
      const { token } = await request(player, '/auth/socket-token');
      const socket = connect(origin, { transports: ['websocket'], auth: { token }, autoConnect: false, reconnection: false });
      sockets.push(socket);
      const ready = event(socket, 'connect');
      socket.connect();
      await ready;
      return socket;
    }
    const a = await openSocket(0);
    let b = await openSocket(1);
    const [pairA, pairB] = await (async () => {
      const ready = Promise.all([event(a, 'pair:started'), event(b, 'pair:started')]);
      const { requestId } = await request(0, '/pairs/requests', 'POST', { to: ids[1] });
      await request(1, `/pairs/requests/${requestId}/accept`, 'POST');
      return ready;
    })();
    assert.equal(pairA.id, pairB.id);
    assert.equal(pairA.partner.id, ids[1]);
    assert.equal(pairB.partner.id, ids[0]);


    const token = 'fixture-android-device-123456789';
    const otherToken = 'fixture-different-device-123456789';
    const { FcmDevice } = await import('../src/models/FcmDevice');
    const register = (player: number, value: string, capable = false) => request(player, '/push/fcm', 'POST', {
      token:value, platform:'android', ...(capable ? {privateChatPreview: 1} : {}),
    });
    await register(0, token, true);
    await register(1, token);
    await request(0, '/push/fcm/unregister', 'POST', {token});
    assert.ok(await FcmDevice.exists({user: ids[1]}), 'late logout does not remove new owner');
    assert.equal(await FcmDevice.exists({user: ids[1], privateChatPreview: 1}), null,
      'legacy claim clears previous preview enrollment');
    assert.equal(await FcmDevice.countDocuments({user: ids[0]}), 0);
    await register(0, otherToken);

    async function waitForPush(type: string, eventId?: string, target?: string) {
      for (let i=0; i<120; i++) {
        const item = outbound.find((entry) => entry.data.type === type &&
          (!eventId || entry.data.eventId === eventId) && (!target || entry.token === target));
        if (item) return item;
        await sleep(25);
      }
      assert.fail(`No ${type} push emitted`);
    }

    const { isUserOnline } = await import('../src/realtime/bus');
    b.disconnect();
    for (let i=0; i<100 && await isUserOnline(ids[1]!); i++) await sleep(20);
    assert.equal(await isUserOnline(ids[1]!), false);

    const draft = {kind:'text', text:'Offline fixture', clientId:'offline-12345',
      replyTo: {id:'old-message',senderId:ids[1],kind:'text',text:'Private quoted text'},
    };
    const accepted = await ack(a,'chat:send',draft);
    assert.equal(accepted.ok,true);
    const duplicate = await request(0,'/chat/messages','POST',draft);
    assert.equal(duplicate.message.id,accepted.data.id);
    const chatPush = await waitForPush('chat', accepted.data.id);
    assert.equal(chatPush.token, token);
    assert.equal(chatPush.data.recipientId, ids[1]);
    assert.equal(chatPush.android.notification.channel_id, 'messages');
    assert.ok(Number(chatPush.android.ttl.slice(0,-1)) > 80_000);
    assert.doesNotMatch(JSON.stringify(chatPush), /Offline fixture|Private quoted text/);
    assert.equal(outbound.filter((entry) => entry.data.eventId === accepted.data.id).length, 1);

    assert.equal((await ack(a,'game:invite',{game:'chess'})).ok,true);
    const invPush = await waitForPush('game_invite');
    assert.equal(invPush.token, token);
    assert.equal(invPush.android.notification.channel_id, 'games');
    assert.ok(Number(invPush.android.ttl.slice(0,-1)) <= 120);

    b = await openSocket(1);
    const synced = await ack(b, 'game:sync');
    assert.equal(synced.data.invite.game,'chess','closed recipient can retrieve a live invite on reconnect');
    assert.equal((await ack(b, 'game:respond', {accept:false})).ok,true);
    const restored = await request(1,'/chat/messages?limit=1');
    assert.deepEqual(restored.items.map((row: any) => row.id),[accepted.data.id]);
    assert.equal(restored.items[0].text,'Offline fixture');
    assert.equal(restored.hasMore,false);
    assert.equal(restored.items[0].replyTo, undefined);
    assert.equal(restored.items[0].replyToId, undefined);
    const previewToken = 'fixture-preview-device-123456789';
    await register(1, previewToken, true);
    const connected = await request(0,'/chat/messages','POST',{
      kind:'text',text:'Connected fixture',clientId:'connected-12345',
      replyTo: {id:accepted.data.id,senderId:ids[1],kind:'text',text:'Private quoted text'},
    });
    assert.equal(connected.message.replyToId, accepted.data.id);
    assert.equal(connected.message.replyTo, undefined);
    const history = await request(1,'/chat/messages');
    const fetchedQuote = history.items.find((item: any) => item.id === connected.message.id);
    assert.equal(fetchedQuote.replyToId, accepted.data.id);
    assert.equal(fetchedQuote.replyTo, undefined);
    const legacy = await waitForPush('chat', connected.message.id, token);
    const preview = await waitForPush('chat', connected.message.id, previewToken);
    assert.equal(preview.data.recipientId, ids[1]);
    assert.equal(preview.android.notification.body, 'Connected fixture');
    assert.equal(preview.android.notification.visibility, 'PRIVATE');
    assert.doesNotMatch(JSON.stringify(legacy), /Connected fixture|Private quoted text/);
    assert.doesNotMatch(JSON.stringify(preview.data), /Connected fixture|Private quoted text/);
    assert.doesNotMatch(JSON.stringify(preview), /Private quoted text/);
    assert.equal(outbound.some((entry) => entry.data.eventId === connected.message.id && entry.token === otherToken), false);
    const nextId = connected.message.id;
    const startTyping = event(a, 'chat:typing');
    b.emit('chat:typing', {typing: true});
    assert.deepEqual(await startTyping, {userId: ids[1], pairId: pairA.id, typing: true});
    const stopTyping = event(a, 'chat:typing');
    b.emit('chat:typing', {typing: false});
    assert.equal((await stopTyping).typing, false);

    const invalidReceipts: unknown[] = [];
    const invalid = (receipt: unknown) => invalidReceipts.push(receipt);
    b.on('chat:read', invalid);
    a.emit('chat:read', {upTo: nextId}); // Cannot mark one's own message seen.
    await sleep(40);
    b.off('chat:read', invalid);
    assert.deepEqual(invalidReceipts, []);
    assert.equal((await request(0, '/chat/messages')).items[0].readAt, null);
    const read = event(a, 'chat:read', (payload) => payload.upTo === nextId);
    b.emit('chat:read', {upTo: nextId});
    const receipt = await read;
    assert.equal(receipt.userId, ids[1]);
    assert.equal(receipt.pairId, pairA.id);
    const readPage = await request(0, '/chat/messages');
    assert.equal(readPage.items.length, 2);
    assert.ok(readPage.items.every((item: any) => item.readAt === receipt.at));
    const repeated = event(a, 'chat:read');
    b.emit('chat:read', {upTo: nextId});
    assert.equal((await repeated).at, receipt.at);

    for (const [emoji, reaction] of [['👍', '👍'], ['🔥', '🔥'], ['🔥', null]]) {
      const echo = event(a, 'chat:message:react', (payload) => payload.id === nextId);
      b.emit('chat:react', {id: nextId, emoji});
      assert.deepEqual(await echo, {id: nextId, userId: ids[1], pairId: pairA.id, emoji, reaction});
      const updated = (await request(0, '/chat/messages')).items.find((row: any) => row.id === nextId);
      assert.deepEqual(updated.reactions, reaction ? {[reaction]: [ids[1]]} : {});
    }
    a.emit('chat:delete',{id:connected.message.id});
    for (let i=0; i<80 && (await request(1,'/chat/messages')).items.length !== 1; i++) await sleep(25);
    const id = accepted.data.id;
    b.emit('chat:edit',{id,text:'not the sender'});
    await sleep(40);
    assert.equal((await request(1,'/chat/messages')).items[0].text,'Offline fixture');

    const edited = event(b,'chat:message:patch');
    a.emit('chat:edit',{id,text:'Updated fixture'});
    await edited;
    assert.equal((await request(1,'/chat/messages')).items[0].text,'Updated fixture');

    const collection = mongoose.connection.collection('chat_delivery');
    const saved = await collection.findOne({clientId:draft.clientId});
    assert.equal(saved?.message, undefined, 'no cleartext field is stored');
    assert.equal(typeof saved?.sealed, 'string');
    assert.doesNotMatch(JSON.stringify(saved), /Updated fixture|Offline fixture|Private quoted text/);
    const indexes = await collection.indexes();
    assert.ok(indexes.some((x)=>x.key?.expiresAt === 1 && x.expireAfterSeconds === 0));
    const removed = event(b,'chat:message:delete');
    a.emit('chat:delete',{id});
    await removed;
    assert.deepEqual((await request(1,'/chat/messages')).items,[]);
    const notRecreated = await ack(a,'chat:send',draft);
    assert.equal(notRecreated.ok,false);
    const savedAfterRemoval = await collection.findOne({clientId:draft.clientId});
    assert.equal(savedAfterRemoval?.sealed, undefined, 'tombstone does not retain ciphertext');

    const expiry = await request(0,'/chat/messages','POST',{...draft,clientId:'expiry-12345'});
    assert.ok(expiry.message.id);
    await collection.updateOne({clientId:'expiry-12345'},{$set:{expiresAt:new Date(0)}});
    assert.deepEqual((await request(1,'/chat/messages')).items,[]);

    const pending = await request(0,'/chat/messages','POST',{...draft,clientId:'unpair-12345'});
    assert.ok(pending.message.id);
    const { endPair } = await import('../src/lib/pairing');
    await endPair(pairA.id, null);
    assert.equal(await collection.countDocuments({pairId:pairA.id}),0);
  } finally {
    sockets.forEach((s) => s.disconnect());
    await realtime.close();
    await mongoose.connection.dropDatabase();
    await mongoose.disconnect();
  }
});
