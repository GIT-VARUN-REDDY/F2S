import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createServer } from 'node:http';
import test from 'node:test';
import mongoose from 'mongoose';

const uri = process.env.PAIRZEE_TEST_MONGO;
const DAY = 86_400_000;
function configure() {
  Object.assign(process.env, {
    NODE_ENV: 'test', LOG_LEVEL: 'silent', MONGODB_URI: uri ?? 'mongodb://127.0.0.1',
    CLOUDINARY_CLOUD_NAME: 'test', CLOUDINARY_API_KEY: 'test', CLOUDINARY_API_SECRET: 'test',
    JWT_ACCESS_SECRET: 'fixture-only-access-secret-never-deploy',
    JWT_REFRESH_SECRET: 'fixture-only-refresh-secret-never-deploy',
    WORKER_SHARED_SECRET: 'fixture-only-worker-secret-never-deploy',
    GROWTH_PILOT_ENABLED: 'true',
    GROWTH_MATCHING_STARTS_AT: '2030-01-05T19:00:00+05:30',
    GROWTH_MATCHING_ENDS_AT: '2030-01-05T20:00:00+05:30',
  });
}

test('Same Brain day and week roll over at fixed India time with 14 distinct prompts', async () => {
  configure();
  const { growthCalendar } = await import('../src/lib/growth');
  const before = new Date('2026-12-06T18:29:59.999Z');
  const after = new Date('2026-12-06T18:30:00.000Z');
  assert.equal(growthCalendar(before).day, '2026-12-06');
  assert.equal(growthCalendar(before).monday, '2026-11-30');
  assert.equal(growthCalendar(after).day, '2026-12-07');
  assert.equal(growthCalendar(after).monday, '2026-12-07');
  assert.equal(new Set(Array.from({ length: 14 }, (_, i) => growthCalendar(new Date(after.getTime() + i * DAY)).prompt)).size, 14);
});

test('growth pilot HTTP: consent, replay, safety, private reveals, exact weekly counts, and invite-only metrics', { skip: !uri, timeout: 25000 }, async (t) => {
  assert.ok(uri);
  const uriParts = new URL(uri);
  assert.equal(uriParts.protocol, 'mongodb:');
  assert.equal(uriParts.hostname, '127.0.0.1', 'Only run on disposable localhost MongoDB');
  configure();
  const { env } = await import('../src/config/env');
  const { cloudinary } = await import('../src/config/cloudinary');
  const { createApp } = await import('../src/app');
  const { signAccessToken } = await import('../src/lib/tokens');
  const { growthCodeDigest } = await import('../src/lib/growth');
  const { GrowthInvite, GrowthRound, GrowthMilestone } = await import('../src/models/Growth');
  const { Pair, PairRequest } = await import('../src/models/Pair');
  const { User } = await import('../src/models/User');
  await mongoose.connect(uri, { dbName: `pairzee_growth_test_${process.pid}_${Date.now()}`, serverSelectionTimeoutMS: 4000 });
  const server = createServer(createApp());
  t.mock.method(cloudinary.api, 'delete_resources_by_prefix', async () => ({ deleted: {} }));
  try {
    await Promise.all([GrowthInvite.init(), GrowthRound.init(), GrowthMilestone.init(), PairRequest.init()]);
    server.listen(0, '127.0.0.1');
    await once(server, 'listening');
    const address = server.address();
    assert.ok(address && typeof address === 'object');
    const base = `http://127.0.0.1:${address.port}/api`;
    const people = await User.create(['Creator', 'Guest', 'Outsider', 'GuestB', 'CreatorB', 'Admin', 'MeetA', 'MeetB'].map((name) => ({
      email: `${name.toLowerCase()}@example.test`, name, onboarded: true, role: name === 'Admin' ? 'admin' : 'user',
    })));
    const uid = (i: number) => people[i]!._id;
    async function request(i: number | null, path: string, status = 200, method = 'GET', body?: object): Promise<any> {
      const response = await fetch(`${base}${path}`, {
        method, headers: {
          ...(i === null ? {} : { Authorization: `Bearer ${signAccessToken(String(uid(i)))}` }),
          'Content-Type': 'application/json', 'X-Client-Platform': 'mobile',
        }, ...(body ? { body: JSON.stringify(body) } : {}),
      });
      const json = await response.json();
      assert.equal(response.status, status, `${method} ${path}: ${JSON.stringify(json)}`);
      if (path.startsWith('/growth')) assert.equal(response.headers.get('cache-control'), 'private, no-store');
      return json;
    }
    const issue = (i: number) => request(i, '/growth/invites', 201, 'POST');
    const redeem = (i: number, code: string, status = 201) => request(i, '/growth/invites/redeem', status, 'POST', { code });
    await request(null, '/growth', 401);
    const originalFlag = env.GROWTH_PILOT_ENABLED;
    try {
      env.GROWTH_PILOT_ENABLED = false;
      assert.deepEqual(await request(0, '/growth'), { enabled: false });
      await request(0, '/growth/invites', 404, 'POST');
    } finally {
      env.GROWTH_PILOT_ENABLED = originalFlag;
    }

    const growth = await request(0, '/growth');
    assert.deepEqual(growth, { enabled: true, pilot: { matchingStartsAt: '2030-01-05T19:00:00+05:30', matchingEndsAt: '2030-01-05T20:00:00+05:30' } });
    await request(0, '/growth/metrics', 403);
    await request(0, '/growth/answer', 403, 'POST', { id: '2026-12-05', choice: 1, guess: 1 });
    const revoked = await issue(0);
    await request(0, '/growth/invites', 200, 'DELETE');
    await redeem(1, revoked.code, 404);
    const expired = await issue(0);
    await GrowthInvite.updateOne({ digest: growthCodeDigest(expired.code) }, { $set: { expiresAt: new Date(0) } });
    await redeem(1, expired.code, 404);
    const { code } = await issue(0);
    assert.match(code, /^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{8}$/);
    assert.equal(await GrowthInvite.exists({ digest: code }), null);
    await redeem(0, code, 404);
    await request(2, '/safety/block', 200, 'POST', { userId: String(uid(0)) });
    await redeem(2, code, 404);
    await User.updateOne({ _id: uid(1) }, { $set: { discoverable: false } });
    await redeem(1, code, 403);
    await User.updateOne({ _id: uid(1) }, { $set: { discoverable: true } });

    const { requestId } = await redeem(1, code);
    await redeem(3, code, 404);
    assert.deepEqual(await request(1, '/pairs/current'), { pair: null });
    assert.deepEqual(await request(0, '/pairs/current'), { pair: null });
    assert.equal((await request(0, '/pairs/requests')).items[0].id, requestId);
    await request(1, `/pairs/requests/${requestId}/accept`, 404, 'POST');
    const { pair } = await request(0, `/pairs/requests/${requestId}/accept`, 200, 'POST');
    assert.equal(pair.partner.id, String(uid(1)));
    assert.equal((await request(1, '/pairs/current')).pair.id, pair.id);
    await request(0, '/growth/invites', 409, 'POST');

    const a = (await request(0, '/growth')).today;
    assert.equal(a.mine, null);
    assert.equal(a.reveal, null);
    assert.equal(a.choices.length, 2);
    await request(0, '/growth/answer', 409, 'POST', { id: '1999-01-01', choice: 1, guess: 1 });
    await request(0, '/growth/answer', 422, 'POST', { id: a.id, choice: 2, guess: 1 });
    const first = await request(0, '/growth/answer', 200, 'POST', { id: a.id, choice: 0, guess: 1 });
    assert.equal(first.today.reveal, null);
    assert.equal(first.weekCount, 0);
    const pending = await request(1, '/growth');
    assert.equal(pending.today.partnerDone, true);
    assert.equal(pending.today.mine, null);
    assert.equal(pending.today.reveal, null);
    assert.equal((await request(2, '/growth')).today, undefined);
    const complete = await request(1, '/growth/answer', 200, 'POST', { id: a.id, choice: 1, guess: 0 });
    assert.deepEqual(complete.today.reveal, { choice: 0, guess: 1 });
    assert.equal(complete.weekCount, 1);
    const retry = await request(0, '/growth/answer', 200, 'POST', { id: a.id, choice: 1, guess: 1 });
    assert.deepEqual(retry.today.mine, { choice: 0, guess: 1 });
    assert.deepEqual(retry.today.reveal, { choice: 1, guess: 0 });
    assert.equal(retry.weekCount, 1);

    // Backdate independent cohort timestamps rather than manipulating the process clock.
    const twoDaysBack = new Date(Date.now() - 2 * DAY);
    await GrowthMilestone.updateOne({ pair: pair.id }, { $set: { pairedAt: twoDaysBack } });
    assert.deepEqual((await request(5, '/growth/metrics')).first24h, { eligiblePairs: 1, bothCompleted: 1 });

    const inviteB = await issue(4);
    const redeemedB = await redeem(3, inviteB.code);
    const { pair: pairB } = await request(4, `/pairs/requests/${redeemedB.requestId}/accept`, 200, 'POST');
    const sevenDaysBack = new Date(Date.now() - 7.5 * DAY);
    const pairBId = new mongoose.Types.ObjectId(pairB.id);
    await Pair.collection.updateOne({ _id: pairBId }, { $set: { createdAt: sevenDaysBack } });
    await GrowthMilestone.updateOne({ pair: pairBId }, { $set: { pairedAt: sevenDaysBack } });
    const b = (await request(3, '/growth')).today;
    await request(3, '/growth/answer', 200, 'POST', { id: b.id, choice: 0, guess: 1 });
    assert.equal((await GrowthMilestone.findOne({ pair: pairBId }).lean())!.day7Left, true);
    assert.equal((await GrowthMilestone.findOne({ pair: pairBId }).lean())!.day7Right, false);
    await request(4, '/growth/answer', 200, 'POST', { id: b.id, choice: 0, guess: 1 });
    await GrowthMilestone.updateOne({ pair: pairBId }, { $set: { pairedAt: new Date(Date.now() - 9 * DAY) } });

    // Legacy request without expiresAt remains acceptable. Organic pairs do not inflate invite cohorts.
    const ordinary = await PairRequest.create({ from: uid(6), to: uid(7) });
    await PairRequest.collection.updateOne({ _id: ordinary._id }, { $unset: { expiresAt: '' } });
    const { pair: organic } = await request(7, `/pairs/requests/${ordinary._id}/accept`, 200, 'POST');
    const round = (await request(6, '/growth')).today;
    await Promise.all([6, 7].map((i) => request(i, '/growth/answer', 200, 'POST', { id: round.id, choice: 1, guess: 0 })));
    assert.equal(await GrowthRound.countDocuments({ pair: organic.id }), 1);
    assert.equal(await GrowthMilestone.exists({ pair: organic.id }), null);

    const metrics = await request(5, '/growth/metrics');
    assert.deepEqual(metrics, {
      cohort: 'invite-originated', activity: 'same-brain', windowDays: 30, issued: 4, redeemed: 2, paired: 2,
      first24h: { eligiblePairs: 2, bothCompleted: 1 }, day7: { eligiblePairs: 1, bothCompleted: 1 },
    });

    // Metrics writes fail open: the answer is still stored and revealed.
    await GrowthRound.deleteMany({ pair: pair.id });
    const faulty = t.mock.method(GrowthMilestone, 'updateOne', () => { throw new Error('fixture failure'); });
    try {
      await request(0, '/growth/answer', 200, 'POST', { id: a.id, choice: 0, guess: 1 });
      assert.equal((await request(1, '/growth/answer', 200, 'POST', { id: a.id, choice: 0, guess: 1 })).weekCount, 1);
      assert.equal(faulty.mock.callCount(), 1);
    } finally {
      faulty.mock.restore();
    }
    const additional = await User.create(['FailableOwner', 'FailableGuest', 'OtherGuest'].map((name) => ({
      email: `${name.toLowerCase()}@example.test`, name, onboarded: true,
    })));
    people.push(...additional);
    const extra = await issue(8);
    const simultaneous = await Promise.all([9, 10].map((i) => fetch(`${base}/growth/invites/redeem`, {
      method: 'POST',
      headers: { Authorization: `Bearer ${signAccessToken(String(uid(i)))}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ code: extra.code }),
    })));
    assert.deepEqual(simultaneous.map((r) => r.status).sort(), [201, 404]);
    const winner = simultaneous[0]!.status === 201 ? 9 : 10;
    const extraPending = await simultaneous[winner - 9]!.json() as { requestId: string };
    const pairMetricsFault = t.mock.method(GrowthMilestone, 'updateOne', () => { throw new Error('fixture pair metric failure'); });
    try {
      const extraPair = await request(8, `/pairs/requests/${extraPending.requestId}/accept`, 200, 'POST');
      assert.equal(pairMetricsFault.mock.callCount(), 1);
      assert.equal((await request(winner, '/pairs/current')).pair.id, extraPair.pair.id);
    } finally {
      pairMetricsFault.mock.restore();
    }

    await request(0, '/safety/block', 200, 'POST', { userId: String(uid(1)) });
    assert.equal((await request(1, '/growth')).today, undefined);
    assert.equal(await GrowthRound.countDocuments({ pair: pair.id }), 0);
  } finally {
    if (server.listening) await new Promise<void>((resolve, reject) => server.close((err) => err ? reject(err) : resolve()));
    await mongoose.connection.dropDatabase();
    await mongoose.disconnect();
  }
});
