import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile, access } from 'node:fs/promises';
import { createChallengeStore, splitCaptures, maxSelfieJpeg } from '../src/lib/live-selfie-challenges';
import { compareLiveSelfie, cosine, loadSelfieModels, pose } from '../src/lib/live-selfie-models';

test('capture failures are actionable and not reported as a face mismatch', async () => {
  const { selfieCaptureError } = await import('../src/lib/live-selfie-feedback');
  assert.equal(selfieCaptureError('profile-face').code, 'SELFIE_PROFILE_FACE');
  assert.equal(selfieCaptureError('turn').code, 'SELFIE_TURN_RETRY');
  assert.equal(selfieCaptureError('live').code, 'SELFIE_LIVE_RETRY');
  assert.equal(selfieCaptureError('front-face').code, 'SELFIE_FRONT_FACE');
  assert.equal(selfieCaptureError('turned-face').code, 'SELFIE_TURN_FACE');
});

test('one owner, one fresh challenge, one photo, one use', () => {
  let now = 5;
  const store = createChallengeStore(() => now);
  const initial = store.issue('accountA', 'original', 'fixture-only')!;
  assert.equal(store.consume('accountB', initial.id, 'original'), undefined);
  assert.equal(store.consume('accountA', initial.id, 'changed'), undefined);
  assert.equal(store.consume('accountA', initial.id, 'original'), undefined);
  const second = store.issue('accountA', 'original', 'fixture-only')!;
  assert.equal(store.consume('accountA', second.id, 'original')?.digest, 'fixture-only');
  assert.equal(store.consume('accountA', second.id, 'original'), undefined);
  const third = store.issue('accountA', 'original', 'fixture-only')!;
  now += 120_000;
  assert.equal(store.consume('accountA', third.id, 'original'), undefined);
});

test('accepts two distinct bounded JPEG frames and rejects malformed packets', () => {
  const a = Buffer.from([255, 216, 123, 255, 217]), b = Buffer.from([255, 216, 124, 255, 217]);
  const header = Buffer.alloc(4);
  header.writeUInt32BE(a.length);
  assert.deepEqual(splitCaptures(Buffer.concat([header, a, b])), [a, b]);
  assert.equal(splitCaptures(Buffer.concat([header, a, a])), undefined);
  assert.equal(splitCaptures(Buffer.concat([header, a, b, Buffer.alloc(maxSelfieJpeg)])), undefined);
  header.writeUInt32BE(0xffffffff);
  assert.equal(splitCaptures(Buffer.concat([header, a, b])), undefined);
});

test('pose uses the eye axis, similarity rejects empty and unrelated embeddings', () => {
  assert.equal(pose([0, 0, 100, 0, 50, 30]), 0);
  assert.ok(pose([0, 0, 100, 0, 67, 30]) > .12);
  assert.ok(pose([0, 0, 100, 0, 33, 30]) < -.12);
  const base = new Float32Array([1, 0, 0]);
  assert.equal(cosine(base, base), 1);
  assert.equal(cosine(base, new Float32Array([0, 1, 0])), 0);
  assert.equal(cosine(base, new Float32Array(3)), -1);
});

test('both pinned CPU models load and reject a repeated still without head motion', async (t) => {
  const assets = new URL('../models/face_recognition_sface_2021dec_int8.onnx', import.meta.url);
  if (process.env.PAIRZEE_TEST_SELFIE_MODELS !== 'true') return t.skip('Run node apps/api/fetch-live-selfie-models.mjs and set PAIRZEE_TEST_SELFIE_MODELS=true.');
  await access(assets);
  const [ort, identity, spoof] = await loadSelfieModels();
  for (const [session, side, count] of [[identity, 112, 128], [spoof, 128, 2]] as const) {
    const input = new ort.Tensor('float32', new Float32Array(3 * side ** 2), [1, 3, side, side]);
    const result = await session.run({ [session.inputNames[0]!]: input });
    assert.equal(result[session.outputNames[0]!]?.data.length, count);
    input.dispose();
    for (const tensor of Object.values(result)) tensor.dispose();
  }
  const fixture = await readFile(new URL('./fixtures/yunet-public-domain-astronaut.jpg', import.meta.url));
  assert.equal(await compareLiveSelfie(fixture, fixture, fixture, 1), 'capture');
});

test('HTTP challenge is account-scoped and Discover enforcement preserves existing pair', {
  skip: !process.env.PAIRZEE_TEST_MONGO, timeout: 20_000,
}, async (t) => {
  const uri = process.env.PAIRZEE_TEST_MONGO!;
  assert.equal(new URL(uri).hostname, '127.0.0.1');
  Object.assign(process.env, {
    NODE_ENV: 'test', LOG_LEVEL: 'silent', MONGODB_URI: uri,
    CLOUDINARY_CLOUD_NAME: 'test', CLOUDINARY_API_KEY: 'test', CLOUDINARY_API_SECRET: 'test',
    JWT_ACCESS_SECRET: 'live-selfie-fixture-access-never-deploy',
    JWT_REFRESH_SECRET: 'live-selfie-fixture-refresh-never-deploy',
    WORKER_SHARED_SECRET: 'live-selfie-fixture-worker-never-deploy',
    DISCOVER_SELFIE_ENABLED: 'true', DISCOVER_SELFIE_ENFORCED: 'true',
  });
  const { default: mongoose } = await import('mongoose');
  const { createApp } = await import('../src/app');
  const { signAccessToken } = await import('../src/lib/tokens');
  const { User } = await import('../src/models/User');
  const { Pair } = await import('../src/models/Pair');
  const { createServer } = await import('node:http');
  const { createHash } = await import('node:crypto');
  await mongoose.connect(uri, { dbName: `selfie_${process.pid}_${Date.now()}` });
  const server = createServer(createApp());
  await new Promise<void>((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', () => { server.off('error', reject); resolve(); });
  });
  t.after(async () => { server.close(); await mongoose.connection.dropDatabase(); await mongoose.disconnect(); });
  const origin = `http://127.0.0.1:${(server.address() as import('node:net').AddressInfo).port}/api`;
  const entry = (id: typeof mongoose.Types.ObjectId.prototype, label: string, verified = false) => ({
    _id: id, email: `${label}@example.test`, onboarded: true, name: label, gender: 'woman', dob: new Date('2000-01-01T00:00:00Z'),
    photos: [{ publicId: `f2s/profiles/${id}/photo`, width: 200, height: 200, ...(verified ? { selfieMatchRevision: 1 } : {}) }],
  });
  const a = new mongoose.Types.ObjectId(), b = new mongoose.Types.ObjectId(), c = new mongoose.Types.ObjectId(), d = new mongoose.Types.ObjectId();
  await User.create([entry(a, 'a'), entry(b, 'b', true), entry(c, 'c'), entry(d, 'd')]);
  const pair = await Pair.create({ members: [a, d] });
  await User.updateMany({ _id: { $in: [a, d] } }, { $set: { pairId: pair._id } });
  const call = (route: string, id = a, init: RequestInit = {}) => fetch(origin + route, {
    ...init, headers: { ...init.headers, authorization: `Bearer ${signAccessToken(String(id))}` },
  });
  const media = Buffer.from([255, 216, 7, 255, 217]);
  const payload = JSON.stringify({ consent: 'live-selfie-v1', frontDigest: createHash('sha256').update(media).digest('hex') });
  const json = { method: 'POST', headers: { 'content-type': 'application/json' } };
  assert.equal((await call('/profile/live-selfie/challenge', a, { ...json, body: '{}' })).status, 400);
  const issued = await call('/profile/live-selfie/challenge', a, { ...json, body: payload });
  assert.equal(issued.status, 200);
  assert.equal(issued.headers.get('cache-control'), 'private, no-store');
  const { challenge } = await issued.json() as { challenge: string };
  const binary = { method: 'POST', headers: { 'content-type': 'application/octet-stream', 'x-selfie-challenge': challenge },
    body: new Uint8Array([0, 0, 0, 5, ...media, ...media]) };
  assert.equal((await call('/profile/live-selfie/submit', c, binary)).status, 400);
  const unchangedCopy = await call('/profile/live-selfie/submit', a, binary);
  assert.equal((await unchangedCopy.json() as { error: { code: string } }).error.code, 'SELFIE_CAPTURE_RETRY');
  const replay = await call('/profile/live-selfie/submit', a, binary);
  assert.equal((await replay.json() as { error: { code: string } }).error.code, 'SELFIE_SESSION_EXPIRED');
  const deck = await call('/discover', c);
  assert.equal(deck.status, 200);
  const listed = (await deck.json() as { items: { id: string; photoVerified?: boolean }[] }).items;
  assert.deepEqual(listed.map((p) => p.id), [String(b)]);
  assert.equal(listed[0]?.photoVerified, true);
  assert.equal((await call('/pairs/current', a)).status, 200);
  const fresh = await User.findById(a).lean();
  assert.equal(String(fresh?.pairId), String(pair._id));
  assert.equal(fresh?.photos[0]?.selfieMatchRevision, undefined);
});
