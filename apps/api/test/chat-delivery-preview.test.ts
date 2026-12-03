import assert from 'node:assert/strict';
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

test('offline text survives reconnect only in opt-in preview, and retries do not duplicate it', { skip: !uri, timeout: 25000 }, async () => {
  assert.ok(uri);
  const local = new URL(uri);
  assert.equal(local.protocol, 'mongodb:');
  assert.equal(local.hostname, '127.0.0.1', 'Run only against a disposable localhost database');
  const dbName = `pairzee_chat_test_${process.pid}_${Date.now()}`;
  Object.assign(process.env, {
    NODE_ENV: 'test', LOG_LEVEL: 'silent', MONGODB_URI: uri,
    CLOUDINARY_CLOUD_NAME: 'test', CLOUDINARY_API_KEY: 'test', CLOUDINARY_API_SECRET: 'test',
    JWT_ACCESS_SECRET: 'fixture-only-access-secret-never-deploy',
    JWT_REFRESH_SECRET: 'fixture-only-refresh-secret-never-deploy',
    WORKER_SHARED_SECRET: 'fixture-only-worker-secret-never-deploy',
    REDIS_URL: '', CHAT_DELIVERY_PREVIEW: 'true',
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


    const { isUserOnline } = await import('../src/realtime/bus');
    b.disconnect();
    for (let i=0; i<100 && await isUserOnline(ids[1]!); i++) await sleep(20);
    assert.equal(await isUserOnline(ids[1]!), false);

    const draft = {kind:'text', text:'Offline fixture', clientId:'offline-12345'};
    const accepted = await ack(a,'chat:send',draft);
    assert.equal(accepted.ok,true);
    const duplicate = await request(0,'/chat/messages','POST',draft);
    assert.equal(duplicate.message.id,accepted.data.id);

    b = await openSocket(1);
    const restored = await request(1,'/chat/messages?limit=1');
    assert.deepEqual(restored.items.map((row: any) => row.id),[accepted.data.id]);
    assert.equal(restored.items[0].text,'Offline fixture');
    assert.equal(restored.hasMore,false);
    const id = accepted.data.id;
    b.emit('chat:edit',{id,text:'not the sender'});
    await sleep(40);
    assert.equal((await request(1,'/chat/messages')).items[0].text,'Offline fixture');

    const edited = event(b,'chat:message:patch');
    a.emit('chat:edit',{id,text:'Updated fixture'});
    await edited;
    assert.equal((await request(1,'/chat/messages')).items[0].text,'Updated fixture');

    const collection = mongoose.connection.collection('chat_delivery_preview');
    const indexes = await collection.indexes();
    assert.ok(indexes.some((x)=>x.key?.expiresAt === 1 && x.expireAfterSeconds === 0));
    const removed = event(b,'chat:message:delete');
    a.emit('chat:delete',{id});
    await removed;
    assert.deepEqual((await request(1,'/chat/messages')).items,[]);
    const notRecreated = await ack(a,'chat:send',draft);
    assert.equal(notRecreated.ok,false);
    const savedAfterRemoval = await collection.findOne({clientId:draft.clientId});
    assert.equal(savedAfterRemoval?.message, undefined, 'tombstone does not retain message body');

    assert.equal((await ack(a,'chat:send',{...draft,clientId:'expiry-12345'})).ok,true);
    await collection.updateOne({clientId:'expiry-12345'},{$set:{expiresAt:new Date(0)}});
    assert.deepEqual((await request(1,'/chat/messages')).items,[]);

    assert.equal((await ack(a,'chat:send',{...draft,clientId:'unpair-12345'})).ok,true);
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
