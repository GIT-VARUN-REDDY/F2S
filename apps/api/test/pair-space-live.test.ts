import assert from 'node:assert/strict';
import { once } from 'node:events';
import { mkdir, writeFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { join } from 'node:path';
import test from 'node:test';
import { setTimeout as sleep } from 'node:timers/promises';
import mongoose from 'mongoose';
import { io as connect, type Socket } from 'socket.io-client';

const uri = process.env.PAIRZEE_TEST_MONGO;
const cases = {
  tictactoe: [{ cell: 4 }, { cell: 0 }],
  connect4: [{ col: 3 }, { col: 3 }],
  chess: [{ from: 'e2', to: 'e4' }, { from: 'e7', to: 'e5' }],
  reversi: [{ cell: 19 }, { cell: 18 }],
  checkers: [{ from: 40, to: 33 }, { from: 17, to: 26 }],
  dots: [{ kind: 'h', idx: 0 }, { kind: 'h', idx: 1 }],
  mancala: [{ pit: 0 }, { pit: 7 }],
  battleship: [{ cell: 0 }, { cell: 0 }],
} as const;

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

test('two paired accounts exchange chat and advance all nine games', { skip: !uri, timeout: 55_000 }, async () => {
  assert.ok(uri);
  const local = new URL(uri);
  assert.equal(local.protocol, 'mongodb:');
  assert.equal(local.hostname, '127.0.0.1', 'Run only against a disposable localhost database');
  const dbName = `pairzee_games_test_${process.pid}_${Date.now()}`;
  Object.assign(process.env, {
    NODE_ENV: 'test', LOG_LEVEL: 'silent', MONGODB_URI: uri,
    CLOUDINARY_CLOUD_NAME: 'test', CLOUDINARY_API_KEY: 'test', CLOUDINARY_API_SECRET: 'test',
    JWT_ACCESS_SECRET: 'fixture-only-access-secret-never-deploy',
    JWT_REFRESH_SECRET: 'fixture-only-refresh-secret-never-deploy',
    WORKER_SHARED_SECRET: 'fixture-only-worker-secret-never-deploy',
    REDIS_URL: '', CHAT_DELIVERY_PREVIEW: 'false',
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

    const chat = event(b, 'chat:message', (message) => message.text === 'Local Pair Space hello');
    assert.equal((await ack(a, 'chat:send', { kind: 'text', text: 'Local Pair Space hello', clientId: 'local-chat' })).ok, true);
    assert.equal((await chat).senderId, ids[0]);

    const fixtures: Record<string, unknown> = {};
    for (const [type, moves] of Object.entries(cases)) {
      const invite = event(b, 'game:invite', (value) => value.game === type);
      assert.equal((await ack(a, 'game:invite', { game: type })).ok, true, type);
      await invite;
      const start = Promise.all([event(a, 'game:state', (value) => value.type === type), event(b, 'game:state', (value) => value.type === type)]);
      assert.equal((await ack(b, 'game:respond', { accept: true })).ok, true, type);
      const [initialA, initialB] = await start;
      assert.deepEqual(initialA.series, { wins: [0, 0], draws: 0 }, 'a fresh invitation starts a new series');
      const order = initialA.players.map((id: string) => ids.indexOf(id)) as number[];
      const clients = [a, b];
      const first = clients[order[0]!]!;
      const second = clients[order[1]!]!;
      const viewer = order[0]!;
      const before = viewer === 0 ? initialA : initialB;
      const wrongTurn = await ack(second, 'game:move', { move: moves[0] });
      assert.equal(wrongTurn.ok, false, `${type} rejected out-of-turn move`);

      const updates = Promise.all([event(a, 'game:state', (value) => value.type === type), event(b, 'game:state', (value) => value.type === type)]);
      const result = await ack(first, 'game:move', { move: moves[0] });
      assert.equal(result.ok, true, `${type}: ${JSON.stringify(result)}`);
      const [afterA, afterB] = await updates;
      const after = viewer === 0 ? afterA : afterB;
      assert.notDeepEqual(after.state, before.state, type);
      if (type === 'battleship') {
        assert.notDeepEqual(afterA.state, afterB.state, 'Battleship is player-specific');
      } else {
        assert.deepEqual(afterA.state, afterB.state, type);
      }
      const sync = await ack(second, 'game:sync');
      assert.equal(sync.ok, true, type);
      assert.deepEqual(sync.data.session.state, order[1] === 0 ? afterA.state : afterB.state, type);
      const secondMove = await ack(second, 'game:move', { move: moves[1] });
      assert.equal(secondMove.ok, true, `${type} second player: ${JSON.stringify(secondMove)}`);
      if (type === 'tictactoe') {
        const saved = await ack(b, 'game:sync');
        b.disconnect();
        b = await openSocket(1);
        const restored = await ack(b, 'game:sync');
        assert.equal(restored.ok, true);
        assert.deepEqual(restored.data.session.state, saved.data.session.state, 'board survives reconnect');
        assert.deepEqual(restored.data.session.series, { wins: [0, 0], draws: 0 });
        const clientsById = new Map([[ids[0], a], [ids[1], b]]);
        const [x, o] = initialA.players.map((id: string) => clientsById.get(id)!);
        for (const [actor, cell] of [[x, 1], [o, 2], [x, 7]] as const) {
          assert.equal((await ack(actor, 'game:move', { move: { cell } })).ok, true);
        }
        for (const client of [a, b]) {
          const done = (await ack(client, 'game:sync')).data.session;
          assert.equal(done.status, 'over');
          assert.deepEqual(done.series, { wins: [1, 0], draws: 0 });
        }
        assert.equal((await ack(a, 'game:rematch')).ok, true);
        const next = (await ack(b, 'game:sync')).data.session;
        assert.equal(next.round, 2);
        assert.deepEqual(next.players, [...initialA.players].reverse());
        assert.deepEqual(next.series, { wins: [0, 1], draws: 0 }, 'wins follow the person after side swap');
        const drawCells = [0, 1, 2, 4, 3, 5, 7, 6, 8];
        for (const [idx, cell] of drawCells.entries()) {
          assert.equal((await ack(idx % 2 === 0 ? o : x, 'game:move', { move: { cell } })).ok, true);
        }
        const draw = (await ack(a, 'game:sync')).data.session;
        assert.equal(draw.state.draw, true);
        assert.deepEqual(draw.series, { wins: [0, 1], draws: 1 }, 'draws count once without awarding a win');
        assert.equal((await ack(b, 'game:rematch')).ok, true);
        const third = (await ack(a, 'game:sync')).data.session;
        assert.equal(third.round, 3);
        assert.deepEqual(third.series, { wins: [1, 0], draws: 1 });

      }
      fixtures[type] = { before: before.state, after: after.state, move: moves[0], me: 0 };
      const closed = event(b, 'game:closed');
      a.emit('game:quit');
      await closed;
      // A single socket plays multiple rounds and then eight different games in milliseconds.
      // Leave room for the real production move limiter without weakening it for tests.
      await sleep(350);
    }

    const pongInvite = event(b, 'game:invite', (value) => value.game === 'pong');
    assert.equal((await ack(a, 'game:invite', { game: 'pong' })).ok, true);
    await pongInvite;
    const pongStart = event(a, 'game:state', (value) => value.type === 'pong');
    assert.equal((await ack(b, 'game:respond', { accept: true })).ok, true);
    const pong = await pongStart;
    const role = pong.players.indexOf(ids[0]);
    const moved = event(a, 'game:state', (value) =>
      value.type === 'pong' && value.state.p[role] < pong.state.p[role]);
    a.emit('pong:input', { dir: -1 });
    const pongAfter = await moved;
    a.emit('pong:input', { dir: 0 });
    const partnerRole = 1 - role;
    const partnerMoved = event(a, 'game:state', (value) =>
      value.type === 'pong' && value.state.p[partnerRole] > pongAfter.state.p[partnerRole]);
    b.emit('pong:input', { dir: 1 });
    await partnerMoved;
    b.emit('pong:input', { dir: 0 });
    fixtures.pong = { before: pong.state, after: pongAfter.state, move: { dir: -1 }, me: role };
    const closePong = event(b, 'game:closed');
    a.emit('game:quit');
    await closePong;

    const stroke = event(b, 'board:stroke');
    a.emit('board:stroke', {
      id: 'draw-test-stroke', brush: 'pen', kind: 'stroke',
      color: '#004466', size: 5, points: [[0.2, 0.3]], done: true,
    });
    await stroke;
    const beforeDrawDrop = await ack(b, 'board:sync');
    assert.equal(beforeDrawDrop.ok, true);
    assert.deepEqual(beforeDrawDrop.data.map((x: {id: string}) => x.id), ['draw-test-stroke']);
    b.disconnect();
    const undone = event(a, 'board:undo');
    a.emit('board:undo');
    await undone;
    b = await openSocket(1);
    const recoveredDraw = await ack(b, 'board:sync');
    assert.equal(recoveredDraw.ok, true);
    assert.deepEqual(recoveredDraw.data, [], 'a reconnecting board does not resurrect undone strokes');

    const { isUserOnline } = await import('../src/realtime/bus');
    b.disconnect();
    for (let i=0; i<100 && await isUserOnline(ids[1]!); i++) {
      await new Promise((resolve) => setTimeout(resolve, 20));
    }
    assert.equal(await isUserOnline(ids[1]!), false);
    const undeliverable = await ack(a, 'chat:send', {
      kind: 'text', text: 'Do not silently lose this', clientId: 'live-only-offline',
    });
    assert.equal(undeliverable.ok, false);
    assert.match(undeliverable.error, /not sent/);
    const noRetention = await request(0, '/chat/messages');
    assert.deepEqual(noRetention.items, [], 'storage remains off by default');

    const fixtureDir = process.env.PAIRZEE_GAME_FIXTURES;
    if (fixtureDir) {
      await mkdir(fixtureDir, { recursive: true });
      await writeFile(join(fixtureDir, 'pair-space-moves.json'), JSON.stringify(fixtures, null, 2));
    }
  } finally {
    sockets.forEach((s) => s.disconnect());
    await realtime.close();
    await mongoose.connection.dropDatabase();
    await mongoose.disconnect();
  }
});
