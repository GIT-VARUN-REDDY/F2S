import assert from 'node:assert/strict';
import { once } from 'node:events';
import { readFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import test from 'node:test';
import { decode, encode } from 'jpeg-js';
import mongoose from 'mongoose';
import { io, type Socket } from 'socket.io-client';
import { checkProfileJpeg } from '../src/lib/profile-face-detector';

const portrait = () => readFile(new URL('./fixtures/yunet-public-domain-astronaut.jpg', import.meta.url));
const emptyImage = () =>
  encode({ width: 256, height: 256, data: Uint8Array.from({ length: 256 ** 2 * 4 }, () => 180) }, 86).data;

test('local YuNet distinguishes a face, a face-free image, and a two-person composition', async (t) => {
  const source = await portrait();
  const before = performance.now();
  assert.equal(await checkProfileJpeg(source), true);
  t.diagnostic(`Model load and first inference: ${Math.round(performance.now() - before)} ms (local Cloud CPU, excludes media network).`);
  assert.equal(await checkProfileJpeg(emptyImage()), false);
  const { width, height, data } = decode(source, { useTArray: true });
  const duplicate = new Uint8Array(width * 2 * height * 4);
  for (let row = 0; row < height; row++) {
    const segment = data.subarray(row * width * 4, (row + 1) * width * 4);
    duplicate.set(segment, row * width * 8);
    duplicate.set(segment, row * width * 8 + width * 4);
  }
  assert.equal(await checkProfileJpeg(encode({ width: width * 2, height, data: duplicate }, 87).data), false);
});

test('cropped positive portrait survives bounded downsize and JPEG recompression', async () => {
  const original = decode(await portrait(), { useTArray: true });
  for (const height of [160, 224, 320]) {
    const width = Math.round(original.width * height / original.height);
    const data = new Uint8Array(width * height * 4);
    for (let y = 0; y < height; y++) {
      for (let x = 0; x < width; x++) {
        const offset = (Math.floor(y * original.height / height) * original.width +
          Math.floor(x * original.width / width)) * 4;
        data.set(original.data.subarray(offset, offset + 4), (y * width + x) * 4);
      }
    }
    for (const quality of [85, 60, 30]) {
      assert.equal(await checkProfileJpeg(encode({ width, height, data }, quality).data), true,
        `Detect a clear single face at ${width}x${height}, JPEG quality ${quality}`);
    }
  }
});

test('same strict face decision for sideways and upside-down delivered JPEGs', async () => {
  const image = decode(await portrait(), { useTArray: true });
  function rotated(source: typeof image, turn: 90 | 180 | 270) {
    const width = turn === 180 ? source.width : source.height;
    const height = turn === 180 ? source.height : source.width;
    const data = new Uint8Array(width * height * 4);
    for (let y = 0; y < source.height; y++) {
      for (let x = 0; x < source.width; x++) {
        const from = (y * source.width + x) * 4;
        const to = turn === 90 ? (x * width + width - y - 1) * 4
          : turn === 270 ? ((height - x - 1) * width + y) * 4
            : ((height - y - 1) * width + width - x - 1) * 4;
        data.set(source.data.subarray(from, from + 4), to);
      }
    }
    return encode({ width, height, data }, 80).data;
  }

  const groupWidth = image.width * 2;
  const group = { width: groupWidth, height: image.height, data: new Uint8Array(groupWidth * image.height * 4) };
  for (let y = 0; y < image.height; y++) {
    const row = image.data.subarray(y * image.width * 4, (y + 1) * image.width * 4);
    group.data.set(row, y * groupWidth * 4);
    group.data.set(row, (y * groupWidth + image.width) * 4);
  }
  for (const turn of [90, 180, 270] as const) {
    assert.equal(await checkProfileJpeg(rotated(image, turn)), true, `Portrait rotated ${turn}°`);
    assert.equal(await checkProfileJpeg(rotated(group, turn)), false, `Group rotated ${turn}°`);
  }
});

const uri = process.env.PAIRZEE_TEST_MONGO;

test('legacy photo gate isolates discovery and requests, then repairs without changing account or pair',
  { skip: !uri, timeout: 25_000 }, async (t) => {
  assert.ok(uri);
  assert.equal(new URL(uri).hostname, '127.0.0.1', 'Use only a disposable local Mongo');
  Object.assign(process.env, {
    NODE_ENV: 'test', LOG_LEVEL: 'silent', MONGODB_URI: uri,
    CLOUDINARY_CLOUD_NAME: 'test', CLOUDINARY_API_KEY: 'test', CLOUDINARY_API_SECRET: 'test',
    JWT_ACCESS_SECRET: 'fixture-only-access-secret-never-deploy',
    JWT_REFRESH_SECRET: 'fixture-only-refresh-secret-never-deploy',
    WORKER_SHARED_SECRET: 'fixture-only-worker-secret-never-deploy',
    PROFILE_FACE_GATE_ENABLED: 'true',
  });
  const { createApp } = await import('../src/app');
  const { initRealtime } = await import('../src/realtime/index');
  const { signAccessToken, signSocketToken } = await import('../src/lib/tokens');
  const { cloudinary } = await import('../src/config/cloudinary');
  const { User } = await import('../src/models/User');
  const { Pair, PairRequest } = await import('../src/models/Pair');
  await mongoose.connect(uri, {
    dbName: `pairzee_face_gate_${process.pid}_${Date.now()}`, serverSelectionTimeoutMS: 4_000,
  });
  const image = await portrait();
  const noFace = emptyImage();
  const goodVersion = 11;
  const newPhoto = (owner: string, name: string) => `f2s/profiles/${owner}/${name}`;
  const mediaIds: string[] = [];
  t.mock.method(cloudinary.api, 'resource', async (id: string) => {
    mediaIds.push(id);
    return { width: 278, height: 320, version: goodVersion, public_id: id };
  });
  const destroyed: string[][] = [];
  t.mock.method(cloudinary.api, 'delete_resources', async (items: string[]) => {
    destroyed.push(items);
    return {};
  });
  const fetchReal = globalThis.fetch;
  const requested: string[] = [];
  t.mock.method(globalThis, 'fetch', async (input: string | URL, opts?: RequestInit) => {
    const url = new URL(input);
    if (url.hostname === '127.0.0.1') return fetchReal(input, opts);
    assert.equal(url.hostname, 'res.cloudinary.com');
    assert.ok(url.pathname.includes(`/v${goodVersion}/`));
    assert.equal(opts?.redirect, 'error');
    requested.push(url.pathname);
    if (url.pathname.endsWith('/unavailable.jpg')) return new Response(null, { status: 503 });
    const selected = url.pathname.endsWith('/noface.jpg') ? noFace : image;
    return new Response(new Uint8Array(selected), { headers: { 'content-type': 'image/jpeg' } });
  });
  const server = createServer(createApp());
  const realtime = await initRealtime(server);
  t.after(async () => {
    server.closeAllConnections();
    await realtime.close();
    await mongoose.connection.dropDatabase().finally(() => mongoose.disconnect());
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const address = server.address();
  assert.ok(address && typeof address === 'object');
  const origin = `http://127.0.0.1:${address.port}`;
  const [eligible, legacy, linked, paired, newMember] = await Promise.all(
    ['eligible', 'legacy', 'linked', 'paired', 'new'].map((name) =>
      User.create({ name, email: `${name}@example.test`, dob: new Date(2000, 0, 1), onboarded: name !== 'new' })),
  );
  const primary = (person: typeof eligible, checked = false) => ({
    publicId: newPhoto(person.id, 'old'), width: 280, height: 300, ...(checked ? { faceCheckRevision: 1 } : {}),
  });
  await User.updateOne({ _id: eligible._id }, { $set: { photos: [primary(eligible, true)] } });
  await User.updateOne({ _id: legacy._id }, { $set: { photos: [primary(legacy)] } });
  const oldGallery = Array.from({length: 6}, (_, i) => ({
    publicId: newPhoto(linked.id, `old-${i}`), width: 280, height: 300,
  }));
  await User.updateOne({ _id: linked._id }, { $set: { photos: oldGallery } });
  await User.updateOne({ _id: paired._id }, { $set: { photos: [primary(paired, true)] } });
  const activePair = await Pair.create({ members: [linked._id, paired._id] });
  await User.updateMany({ _id: { $in: [linked._id, paired._id] } }, { $set: { pairId: activePair._id } });
  const status = async (person: typeof eligible, path: string, method = 'GET', body?: object) => {
    const res = await fetch(`${origin}/api${path}`, {
      method,
      headers: {
        'X-Client-Platform': 'mobile', 'Content-Type': 'application/json',
        Authorization: 'Bearer ' + signAccessToken(person.id),
      },
      body: body === undefined ? undefined : JSON.stringify(body),
      signal: AbortSignal.timeout(7_300),
    });
    const bodyJson = await res.json() as {
      error: {code: string};
      user: {id: string; pairId: string; profilePhotoRequired: boolean; photos: Array<{publicId: string}>};
      items: Array<{id: string}>;
      fields: Record<string, string>;
      profile: {id: string} | null;
      pair: {id: string};
    };
    return [res.status, bodyJson] as const;
  };

  assert.equal((await status(legacy, '/auth/me'))[1].user.profilePhotoRequired, true);
  assert.equal((await status(newMember, '/auth/me'))[1].user.profilePhotoRequired, true);
  assert.equal((await status(eligible, '/auth/me'))[1].user.profilePhotoRequired, false);
  assert.equal((await status(legacy, '/discover'))[1].error.code, 'PROFILE_PHOTO_REQUIRED');
  assert.equal((await status(linked, '/pairs/current'))[1].error.code, 'PROFILE_PHOTO_REQUIRED');
  assert.equal((await status(linked, '/chat'))[1].error.code, 'PROFILE_PHOTO_REQUIRED');
  assert.equal((await status(linked, '/auth/socket-token'))[1].error.code, 'PROFILE_PHOTO_REQUIRED');
  const deniedSocket = io(origin, {
    auth: { token: signSocketToken(linked.id) }, autoConnect: false, reconnection: false,
  });
  t.after(() => deniedSocket.close());
  const denied = new Promise<Error>((resolve, reject) => {
    deniedSocket.once('connect_error', resolve);
    deniedSocket.once('connect', () => reject(new Error('Legacy socket admitted')));
  });
  deniedSocket.connect();
  assert.equal((await denied).message, 'PROFILE_PHOTO_REQUIRED');
  deniedSocket.close();
  const caller: Socket = io(origin, {
    auth: { token: signSocketToken(paired.id) }, autoConnect: false, reconnection: false,
  });
  try {
    const callerReady = new Promise<void>((resolve, reject) => {
      caller.once('connect', resolve);
      caller.once('connect_error', reject);
    });
    caller.connect();
    await callerReady;
    const reply = await caller.timeout(3_000).emitWithAck('call:invite', { mode: 'video' });
    assert.equal(reply.ok, false);
    assert.match(reply.error, /update their profile photo/);
  } finally {
    caller.close();
  }

  assert.equal((await status(eligible, '/discover'))[1].items.some((item: {id: string}) => item.id === legacy.id), false);
  assert.equal((await status(eligible, '/discover/daily'))[1].profile, null);
  assert.equal((await status(eligible, '/discover/swipe', 'POST', { userId: legacy.id, action: 'heart' }))[0], 404);
  const oldRequest = await PairRequest.create({ from: legacy._id, to: eligible._id });
  assert.deepEqual((await status(eligible, '/pairs/requests'))[1].items, []);
  assert.equal((await status(eligible, `/pairs/requests/${oldRequest.id}/accept`, 'POST'))[0], 404);
  assert.equal((await PairRequest.findById(oldRequest.id))?.status, 'pending');

  const upload = await status(linked, '/uploads/sign', 'POST', { kind: 'profile' });
  assert.equal(upload[0], 200);
  assert.equal(upload[1].fields.overwrite, 'false');
  assert.equal((await status(linked, '/uploads/sign', 'POST', {kind: 'chat_image'}))[1].error.code, 'PROFILE_PHOTO_REQUIRED');
  const repair = (person: typeof eligible, publicId: string) => status(person, '/profile/main-photo', 'PATCH', {publicId});
  for (const attack of [
    primary(eligible, true).publicId,
    `f2s/profiles/${linked.id}/../${eligible.id}/portrait`,
    `f2s/profiles/${linked.id}/%2fportrait`,
    'https://example.test/avatar.jpg',
  ]) assert.equal((await repair(linked, attack))[1].error.code, 'BAD_PHOTO');
  assert.deepEqual(mediaIds, [], 'none of the disallowed ids touch Cloudinary metadata or pixels');
  assert.deepEqual(requested, []);
  assert.equal((await repair(linked, newPhoto(linked.id, 'noface')))[1].error.code, 'PROFILE_PHOTO_NO_CLEAR_FACE');
  assert.equal((await repair(linked, newPhoto(linked.id, 'unavailable')))[0], 503);
  assert.equal((await status(linked, '/auth/me'))[1].user.profilePhotoRequired, true);
  const fixed = await repair(linked, newPhoto(linked.id, 'portrait'));
  assert.equal(fixed[0], 200);
  assert.equal(fixed[1].user.id, linked.id);
  assert.equal(fixed[1].user.pairId, activePair.id);
  assert.equal(fixed[1].user.profilePhotoRequired, false);
  assert.equal('faceCheckRevision' in fixed[1].user.photos[0]!, false);
  assert.deepEqual(fixed[1].user.photos.map((p) => p.publicId), [
    newPhoto(linked.id, 'portrait'), ...oldGallery.slice(1).map((p) => p.publicId),
  ]);
  assert.deepEqual(destroyed, [[oldGallery[0]!.publicId]], 'replace only old primary at full gallery');
  assert.equal((await status(linked, '/pairs/current'))[1].pair.id, activePair.id);
  assert.equal((await status(linked, '/auth/socket-token'))[0], 200);
  assert.equal((await Pair.findById(activePair.id))?.status, 'active');

  const onboarding = (id: string) => ({
    name: 'New user', dob: '2000-01-01', gender: 'woman',
    lookingFor: ['man'], interests: ['gaming', 'anime', 'movies'],
    photos: [{ publicId: id, width: 1, height: 1, faceCheckRevision: 1 }],
    discoverable: false,
  });
  const rejectNew = await status(newMember, '/profile', 'PUT', onboarding(newPhoto(newMember.id, 'noface')));
  assert.equal(rejectNew[1].error.code, 'PROFILE_PHOTO_NO_CLEAR_FACE', 'client-supplied approval is ignored');
  assert.equal((await User.findById(newMember.id))?.onboarded, false);
  const approvedNew = await status(newMember, '/profile', 'PUT', onboarding(newPhoto(newMember.id, 'portrait')));
  assert.equal(approvedNew[0], 200);
  assert.equal(approvedNew[1].user.profilePhotoRequired, false);
  const persistedNew = await User.findById(newMember.id);
  assert.equal(persistedNew?.onboarded, true);
  assert.equal(persistedNew?.photos[0]?.width, 278, 'trusted media dimensions override user input');

  assert.equal((await repair(legacy, newPhoto(legacy.id, 'portrait')))[0], 200);
  assert.equal((await status(eligible, '/discover'))[1].items[0]!.id, legacy.id);
  assert.equal((await status(eligible, '/pairs/requests'))[1].items[0]!.id, oldRequest.id);
  assert.equal((await status(eligible, `/pairs/requests/${oldRequest.id}/accept`, 'POST'))[0], 200);
});
