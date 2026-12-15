import assert from 'node:assert/strict';
import { once } from 'node:events';
import test from 'node:test';
import express, { type ErrorRequestHandler } from 'express';
import mongoose from 'mongoose';

const mongo = process.env.PAIRZEE_TEST_MONGO;
Object.assign(process.env, {
  NODE_ENV: 'test', MONGODB_URI: mongo ?? 'mongodb://127.0.0.1:27017',
  JWT_ACCESS_SECRET: 'test-only-access-secret-01234567890123456789',
  JWT_REFRESH_SECRET: 'test-only-refresh-secret-01234567890123456789',
  WORKER_SHARED_SECRET: 'test-only-worker-secret-01234567890123456789',
  CLOUDINARY_CLOUD_NAME: 'fixture', CLOUDINARY_API_KEY: 'fixture',
  CLOUDINARY_API_SECRET: 'fixture', DISCOVER_SELFIE_ENABLED: 'true',
  DISCOVER_SELFIE_PILOT_ACCOUNTS: '', DISCOVER_SELFIE_ENFORCED: 'false',
});

test('selfie metadata is read only by its owner, expires safely, and is bound to the current main photo', { skip: !mongo }, async () => {
  const { User } = await import('../src/models/User');
  const { liveSelfieRouter, SELFIE_BACKGROUND_MS } = await import('../src/routes/live-selfie');
  const { signAccessToken } = await import('../src/lib/tokens');
  const { LIVE_SELFIE_REVISION } = await import('../src/lib/live-selfie-policy');
  await mongoose.connect(mongo!, { dbName: 'selfie_status_test_' + process.pid });
  const app = express();
  app.use('/selfie', liveSelfieRouter);
  const errors: ErrorRequestHandler = (err, _req, res, _next) => {
    res.status(err.status ?? 500).json({ code: err.code });
  };
  app.use(errors);
  const server = app.listen(0, '127.0.0.1');
  try {
    await once(server, 'listening');
    const address = server.address();
    assert.ok(address && typeof address !== 'string');
    const url = 'http://127.0.0.1:' + address.port + '/selfie/status';
    const owner = await User.create({ email: 'owner@example.test', name: 'Owner' });
    const other = await User.create({ email: 'other@example.test', name: 'Other' });
    const photo = 'f2s/photos/' + owner.id + '/photo';
    const job = {
      id: 'abcdef012345abcdef012345', photoId: photo, state: 'pending',
      deadline: new Date(Date.now() + SELFIE_BACKGROUND_MS),
    };
    await User.updateOne({ _id: owner._id }, { $set: {
      photos: [{ publicId: photo, width: 320, height: 480 }], selfieJob: job,
    } });
    const read = async (id: string, check = '') => {
      const r = await fetch(url + check, { headers: { authorization: 'Bearer ' + signAccessToken(id) } });
      assert.equal(r.status, 200);
      assert.equal(r.headers.get('cache-control'), 'private, no-store');
      return await r.json() as { state: string; id?: string; message?: string; photoId?: string; user?: { photoVerified?: boolean; selfieJob?: unknown } };
    };
    const unauthenticated = await fetch(url);
    assert.equal(unauthenticated.status, 401);
    await unauthenticated.arrayBuffer();
    assert.deepEqual(await read(other.id, '?id=' + job.id), { state: 'none' });
    const pending = await read(owner.id);
    assert.equal(pending.state, 'pending');
    assert.equal(pending.id, job.id);
    assert.equal(pending.photoId, undefined);
    assert.equal(pending.user, undefined);
    assert.equal((await User.findById(owner._id))?.selfieJob, undefined);
    await User.updateOne({ _id: owner._id }, { $set: { 'selfieJob.deadline': new Date(Date.now() - 1) } });
    const late = await read(owner.id);
    assert.equal(late.state, 'retry');
    assert.match(late.message ?? '', /isn’t a rejection/);
    await User.updateOne({ _id: owner._id }, { $set: { 'selfieJob.state': 'verified' } });
    assert.equal((await read(owner.id)).state, 'none');
    await User.updateOne({ _id: owner._id }, { $set: { 'photos.0.selfieMatchRevision': LIVE_SELFIE_REVISION } });
    const success = await read(owner.id);
    assert.equal(success.state, 'verified');
    assert.equal(success.user?.photoVerified, true);
    assert.equal(success.user?.selfieJob, undefined);
    await User.updateOne({ _id: owner._id }, { $set: { 'photos.0.publicId': photo + '-changed' } });
    assert.equal((await read(owner.id)).state, 'none');
  } finally {
    await new Promise<void>((resolve, reject) => server.close((error) => error ? reject(error) : resolve()));
    await mongoose.connection.dropDatabase();
    await mongoose.disconnect();
  }
});
