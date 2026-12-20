import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createServer } from 'node:http';
import test from 'node:test';
import mongoose from 'mongoose';
import {
  assertYourTurnRound,
  yourTurnContributionId,
  yourTurnDrawingSchema,
  yourTurnResponse,
  yourTurnRound,
} from '../src/lib/your-turn';

const left = { strokes: [{ points: [[0.05, 0.25], [0.4, 0.75]] as [number, number][] }] };
const right = { strokes: [{ points: [[0.95, 0.15]] as [number, number][] }] };

test('daily drawing rounds rotate in UTC and have a bounded retention deadline', () => {
  const round = yourTurnRound(new Date('2026-12-21T23:59:59.999Z'));
  const next = yourTurnRound(new Date('2026-12-22T00:00:00.000Z'));
  assert.equal(round.day, '2026-12-21');
  assert.equal(next.day, '2026-12-22');
  assert.notEqual(round.prompt, next.prompt);
  assert.equal(round.expiresAt.toISOString(), '2026-12-28T00:00:00.000Z');
});

test('drawing validation rejects empty, oversized and invalid normalized strokes', () => {
  assert.ok(yourTurnDrawingSchema.safeParse(left).success);
  assert.ok(yourTurnDrawingSchema.safeParse(right).success);
  const fullStroke = { points: Array.from({ length: 128 }, () => [0, 1]) };
  assert.ok(yourTurnDrawingSchema.safeParse({ strokes: Array.from({ length: 16 }, () => fullStroke) }).success);
  for (const drawing of [
    { strokes: [] },
    { strokes: [{ points: [] }] },
    { strokes: [{ points: [[0, -0.1]] }] },
    { strokes: [{ points: [[0, 1.1]] }] },
    { strokes: [{ points: [[0, Number.NaN]] }] },
    { strokes: [{ points: [[0, Infinity]] }] },
    { strokes: [{ points: [[0, 1, 1]] }] },
    { strokes: [{ points: [[0, 1]], extra: 'no' }] },
    { strokes: [{ points: Array.from({ length: 129 }, () => [0, 1]) }] },
    { strokes: Array.from({ length: 65 }, () => ({ points: [[0, 1]] })) },
    { strokes: Array.from({ length: 17 }, () => fullStroke) },
  ]) {
    assert.equal(yourTurnDrawingSchema.safeParse(drawing).success, false);
  }
});

test('only both participants submitting reveals the exact partner drawing', () => {
  const scope = { pairId: 'pair', memberId: 'ari', partnerId: 'nila' };
  const round = yourTurnRound(new Date('2026-12-21T00:00:00.000Z'));
  const theirKey = yourTurnContributionId('pair', round.day, 'nila');
  const myKey = yourTurnContributionId('pair', round.day, 'ari');
  const drawings = new Map([[theirKey, right], [yourTurnContributionId('old-pair', round.day, 'ari'), left]]);
  const waiting = yourTurnResponse(scope, round, drawings);
  assert.equal(waiting.submitted, false);
  assert.equal(waiting.partnerSubmitted, true);
  assert.equal(waiting.partnerDrawing, null);
  assert.equal(waiting.ownDrawing, null);
  drawings.set(myKey, left);
  assert.deepEqual(yourTurnResponse(scope, round, drawings).partnerDrawing, right);
  assert.deepEqual(yourTurnResponse(scope, round, drawings).ownDrawing, left);
  assert.equal(yourTurnResponse(scope, yourTurnRound(round.expiresAt), drawings).partnerDrawing, null);
  assert.throws(() => assertYourTurnRound(scope, round.day, { pairId: 'old-pair', day: round.day, drawing: left }),
    { code: 'YOUR_TURN_PAIR_CHANGED' });
  assert.throws(() => assertYourTurnRound(scope, round.day, { pairId: 'pair', day: '2026-12-20', drawing: left }),
    { code: 'YOUR_TURN_DAY_CHANGED' });
});

const mongo = process.env.PAIRZEE_TEST_MONGO;
test('Your Turn HTTP gates reveal, protects pair changes, and persists first submissions only', {
  skip: !mongo,
  timeout: 25000,
}, async () => {
  assert.ok(mongo);
  const uri = new URL(mongo);
  assert.equal(uri.protocol, 'mongodb:');
  assert.equal(uri.hostname, '127.0.0.1', 'Use only disposable Mongo on localhost');
  Object.assign(process.env, {
    NODE_ENV: 'test', LOG_LEVEL: 'silent', MONGODB_URI: mongo,
    CLOUDINARY_CLOUD_NAME: 'test', CLOUDINARY_API_KEY: 'test', CLOUDINARY_API_SECRET: 'test',
    JWT_ACCESS_SECRET: 'fixture-only-access-secret-never-deploy',
    JWT_REFRESH_SECRET: 'fixture-only-refresh-secret-never-deploy',
    WORKER_SHARED_SECRET: 'fixture-only-worker-secret-never-deploy',
    PAIRZEE_OUR_WORLD_PREVIEW: 'true',
  });
  const { createApp } = await import('../src/app');
  const { env } = await import('../src/config/env');
  const { signAccessToken } = await import('../src/lib/tokens');
  const { Pair } = await import('../src/models/Pair');
  const { User } = await import('../src/models/User');
  const { YOUR_TURN_COLLECTION } = await import('../src/routes/your-turn');
  await mongoose.connect(mongo, {
    autoIndex: false,
    dbName: `pairzee_your_turn_fixture_${process.pid}_${Date.now()}`,
    serverSelectionTimeoutMS: 4000,
  });
  env.PAIRZEE_OUR_WORLD_PREVIEW = false;
  const disabled = createServer(createApp());
  env.PAIRZEE_OUR_WORLD_PREVIEW = true;
  const server = createServer(createApp());
  try {
    for (const s of [disabled, server]) {
      s.listen(0, '127.0.0.1');
      await once(s, 'listening');
    }
    const disabledAddress = disabled.address();
    const address = server.address();
    assert.ok(disabledAddress && typeof disabledAddress === 'object');
    assert.ok(address && typeof address === 'object');
    const endpoint = `http://127.0.0.1:${address.port}/api/your-turn`;
    const noFeature = await fetch(`http://127.0.0.1:${disabledAddress.port}/api/your-turn`);
    assert.equal(noFeature.status, 404);
    assert.equal((await fetch(endpoint)).status, 401);
    const [ari, nila, outsider] = await User.create([
      { email: 'ari@example.test', name: 'Ari', onboarded: true },
      { email: 'nila@example.test', name: 'Nila', onboarded: true },
      { email: 'outsider@example.test', name: 'Other', onboarded: true },
    ]);
    assert.ok(ari && nila && outsider);
    const pair = await Pair.create({ members: [ari._id, nila._id] });
    const pairId = String(pair._id);
    await User.updateMany({ _id: { $in: [ari._id, nila._id] } }, { $set: { pairId: pair._id } });

    const request = async (userId: string, body?: object) => {
      const response = await fetch(endpoint + (body ? '/contribution' : ''), {
        method: body ? 'POST' : 'GET',
        headers: { Authorization: `Bearer ${signAccessToken(userId)}`, 'Content-Type': 'application/json' },
        body: body ? JSON.stringify(body) : undefined,
      });
      const json = await response.json() as {
        data: ReturnType<typeof yourTurnResponse>;
        error: { code: string };
      };
      return { status: response.status, cache: response.headers.get('cache-control'), json };
    };
    const a = String(ari._id), n = String(nila._id), o = String(outsider._id);
    assert.equal((await request(o)).status, 403);
    const start = await request(a);
    assert.equal(start.status, 200);
    assert.equal(start.cache, 'private, no-store');
    const { day } = start.json.data;
    assert.equal(start.json.data.pairId, pairId);
    assert.equal(start.json.data.ownDrawing, null);
    const badDay = await request(a, { pairId, day: '1970-01-01', drawing: left });
    assert.equal(badDay.status, 409);
    assert.equal(badDay.json.error.code, 'YOUR_TURN_DAY_CHANGED');
    assert.equal((await request(a, { pairId, day, drawing: { strokes: [] } })).status, 422);

    const arr = await Promise.all([left, right].map(drawing => request(a, { pairId, day, drawing })));
    assert.equal(arr[0]!.status, 200);
    assert.equal(arr[1]!.status, 200);
    const own = arr[0]!.json.data.ownDrawing;
    assert.deepEqual(arr[1]!.json.data.ownDrawing, own);
    const retry = await request(a, { pairId, day, drawing: { strokes: [{ points: [[0.2, 0.4]] }] } });
    assert.deepEqual(retry.json.data.ownDrawing, own);
    const wait = await request(n);
    assert.equal(wait.json.data.ownDrawing, null);
    assert.equal(wait.json.data.partnerDrawing, null);
    assert.equal(wait.json.data.partnerSubmitted, true);

    const reveal = await request(n, { pairId, day, drawing: right });
    assert.equal(reveal.status, 200);
    assert.deepEqual(reveal.json.data.partnerDrawing, own);
    assert.deepEqual((await request(a)).json.data.partnerDrawing, right);
    const db = mongoose.connection.db!;
    const rows = db.collection(YOUR_TURN_COLLECTION);
    assert.equal(await rows.countDocuments(), 2);
    const retention = (await rows.indexes()).find((idx) => idx.key.expiresAt === 1);
    assert.equal(retention?.expireAfterSeconds, 0);

    // A user document pointing at someone else's pair still cannot reveal it.
    await User.updateOne({ _id: outsider._id }, { $set: { pairId: pair._id } });
    assert.equal((await request(o)).json.error.code, 'PAIR_ENDED');
    await Pair.updateOne({ _id: pair._id }, { $set: { status: 'ended' } });
    assert.equal((await request(a)).json.error.code, 'PAIR_ENDED');
    const nextPair = await Pair.create({ members: [ari._id, outsider._id] });
    await User.updateMany({ _id: { $in: [ari._id, outsider._id] } }, { $set: { pairId: nextPair._id } });
    const stale = await request(a, { pairId, day, drawing: left });
    assert.equal(stale.status, 409);
    assert.equal(stale.json.error.code, 'YOUR_TURN_PAIR_CHANGED');
    assert.equal((await request(a)).json.data.partnerDrawing, null);
    assert.equal((await request(a)).json.data.ownDrawing, null);
  } finally {
    for (const s of [disabled, server]) {
      if (s.listening) await new Promise<void>((resolve) => {
        s.close(() => resolve());
        s.closeAllConnections();
      });
    }
    await mongoose.connection.dropDatabase();
    await mongoose.disconnect();
  }
});
