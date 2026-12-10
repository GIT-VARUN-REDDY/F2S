import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';

test('disabled or enabled gate skips preflight; otherwise verifies and cleans one diagnostic asset', { timeout: 10_000 }, async (t) => {
  Object.assign(process.env, {
    NODE_ENV: 'test', LOG_LEVEL: 'silent', MONGODB_URI: 'mongodb://127.0.0.1:27049',
    CLOUDINARY_CLOUD_NAME: 'test', CLOUDINARY_API_KEY: 'test', CLOUDINARY_API_SECRET: 'test',
    JWT_ACCESS_SECRET: 'fixture-only-access-secret-never-deploy',
    JWT_REFRESH_SECRET: 'fixture-only-refresh-secret-never-deploy',
    WORKER_SHARED_SECRET: 'fixture-only-worker-secret-never-deploy',
    PROFILE_FACE_GATE_ENABLED: 'false', PROFILE_FACE_PREFLIGHT: 'false',
  });
  const { startProfileFacePreflight, runPreflight } = await import('../src/lib/profile-face-preflight');
  const { cloudinary } = await import('../src/config/cloudinary');
  const { env } = await import('../src/config/env');
  const { logger } = await import('../src/config/logger');
  const photo = await readFile(new URL('./fixtures/yunet-public-domain-astronaut.jpg', import.meta.url));
  const assets: string[] = [];
  const deletes: string[] = [];
  const logs: { status: string; stage?: string; cleanup: string }[] = [];
  let metadataFails = false;
  let cleanupFails = false;
  let finish: () => void;
  const finished = new Promise<void>((resolve) => { finish = resolve; });
  t.mock.method(logger, 'info', (data: typeof logs[number]) => { logs.push(data); finish(); });
  t.mock.method(logger, 'warn', (data: typeof logs[number]) => { logs.push(data); finish(); });
  t.mock.method(cloudinary.uploader, 'upload', async (source: string, options: {public_id: string; overwrite: boolean}) => {
    assert.equal(source, `data:image/jpeg;base64,${photo.toString('base64')}`);
    assert.match(options.public_id, /^f2s\/diagnostics\/profile-face-preflight-[a-f0-9-]{36}$/);
    assert.equal(options.overwrite, false);
    assets.push(options.public_id);
    return { public_id: options.public_id };
  });
  t.mock.method(cloudinary.api, 'resource', async (id: string) => {
    assert.equal(id, assets.at(-1));
    if (metadataFails) throw new Error('secret in cloud SDK error');
    return { height: 256, width: 256, version: 11 };
  });
  t.mock.method(cloudinary.uploader, 'destroy', async (id: string) => {
    assert.equal(id, assets.at(-1));
    deletes.push(id);
    return { result: cleanupFails ? 'pending' : 'ok' };
  });
  t.mock.method(globalThis, 'fetch', async (url: URL) => {
    assert.equal(url.hostname, 'res.cloudinary.com');
    assert.match(url.pathname, /\/v11\/f2s\/diagnostics\/profile-face-preflight-/);
    return new Response(new Uint8Array(photo), { headers: { 'Content-Type': 'image/jpeg' } });
  });

  startProfileFacePreflight();
  env.PROFILE_FACE_PREFLIGHT = true;
  env.PROFILE_FACE_GATE_ENABLED = true;
  startProfileFacePreflight();
  assert.deepEqual(assets, []);
  env.PROFILE_FACE_GATE_ENABLED = false;
  startProfileFacePreflight();
  startProfileFacePreflight();
  await finished;
  assert.equal(assets.length, 1);
  assert.deepEqual(deletes, assets);
  assert.deepEqual(logs, [{ status: 'passed', cleanup: 'ok' }]);

  metadataFails = true;
  cleanupFails = true;
  await runPreflight();
  assert.equal(new Set(assets).size, 2);
  assert.deepEqual(deletes, assets);
  assert.deepEqual(logs[1], { status: 'failed', stage: 'metadata', cleanup: 'unconfirmed' });
});
