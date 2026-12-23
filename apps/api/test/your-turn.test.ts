import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createServer } from 'node:http';
import test from 'node:test';
import mongoose from 'mongoose';
import { utcDayKey, utcDayNumber } from '../src/lib/your-turn-streak';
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
}, async (t) => {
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
    assert.deepEqual(start.json.data.streak, { currentDays: 0, bestDays: 0, completedToday: false });
    const db = mongoose.connection.db!;
    const rows = db.collection<{ _id: string; drawing: typeof left; expiresAt: Date }>(YOUR_TURN_COLLECTION);
    const today = utcDayNumber(new Date(day + 'T00:00:00Z'));
    const completedDays = [today - 4, today - 3, today - 1];
    // Real pre-rollout contributions: recover verified shared completions only
    // while retained. One-sided and expired rounds are not invented as wins.
    await rows.createIndex({ expiresAt: 1 }, { expireAfterSeconds: 0 });
    await rows.insertMany([
      ...completedDays.flatMap(d => [a, n].map(id => ({ _id: yourTurnContributionId(pairId, utcDayKey(d), id),
        drawing: left, expiresAt: yourTurnRound(new Date(utcDayKey(d) + 'T00:00:00Z')).expiresAt }))),
      { _id: yourTurnContributionId(pairId, utcDayKey(today - 2), a), drawing: left,
        expiresAt: yourTurnRound(new Date(utcDayKey(today - 2) + 'T00:00:00Z')).expiresAt },
      ...[a, n].map(id => ({ _id: yourTurnContributionId(pairId, utcDayKey(today - 7), id), drawing: right,
        expiresAt: new Date(Date.now() - 1000) })),
    ]);
    for (const id of [a, n]) assert.deepEqual((await request(id)).json.data.streak,
      { currentDays: 1, bestDays: 2, completedToday: false });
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
    assert.deepEqual(wait.json.data.streak, { currentDays: 1, bestDays: 2, completedToday: false });

    // Force the aggregate write to fail after the drawing itself persists.
    // A retry must recover the same completed round, never duplicate it or
    // replace the first submitted drawing.
    const failedWrite = t.mock.method(Pair, 'updateOne', () => Promise.reject(new Error('fixture write failure')));
    const failed = await request(n, { pairId, day, drawing: right });
    assert.equal(failed.status, 503);
    failedWrite.mock.restore();
    assert.ok(await rows.findOne({ _id: yourTurnContributionId(pairId, day, n) }));
    const retried = await Promise.all([
      request(n, { pairId, day, drawing: left }),
      request(n, { pairId, day, drawing: right }),
      request(a), request(n),
    ]);
    for (const result of retried) {
      assert.equal(result.status, 200);
      assert.deepEqual(result.json.data.streak, { currentDays: 2, bestDays: 2, completedToday: true });
    }
    assert.deepEqual(retried[0]!.json.data.partnerDrawing, own);
    assert.deepEqual((await request(a)).json.data.partnerDrawing, right);
    assert.equal(await rows.countDocuments({ _id: { $in: [yourTurnContributionId(pairId, day, a), yourTurnContributionId(pairId, day, n)] } }), 2);
    const retention = (await rows.indexes()).find((idx) => idx.key.expiresAt === 1);
    assert.equal(retention?.expireAfterSeconds, 0);
    let aggregate = await Pair.findById(pair._id).lean();
    assert.deepEqual(aggregate?.yourTurnStreak?.recentCompletedDays, [...completedDays, today]);
    assert.doesNotMatch(JSON.stringify(aggregate?.yourTurnStreak), /drawing|strokes|points/);
    // Advance the aggregate calculation beyond all retained artwork. This
    // uses the actual Mongo storage CAS, without modifying the machine clock.
    const { reconcileYourTurnStreak } = await import('../src/lib/your-turn-streak-storage');
    const scope = { pairId, memberId: a, partnerId: n };
    await rows.deleteMany({}); // disposable fixture simulates expired drawings
    assert.deepEqual(await reconcileYourTurnStreak(scope, today + 9, []),
      { currentDays: 0, bestDays: 2, completedToday: false });
    aggregate = await Pair.findById(pair._id).lean();
    assert.deepEqual(aggregate?.yourTurnStreak?.recentCompletedDays, []);
    assert.equal(aggregate?.yourTurnStreak?.anchor.best, 2);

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
    assert.deepEqual((await request(a)).json.data.streak, { currentDays: 0, bestDays: 0, completedToday: false });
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
