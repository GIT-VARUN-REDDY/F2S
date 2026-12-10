import assert from 'node:assert/strict';
import { encode } from 'jpeg-js';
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
  let version: number | undefined = 11;
  let delivery: 'normal' | 'http' | 'wrong-mime' | 'corrupt-jpeg' | 'network' | 'blank' | 'too-large' = 'normal';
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
    return { height: 256, width: 256, version };
  });
  t.mock.method(cloudinary.uploader, 'destroy', async (id: string) => {
    assert.equal(id, assets.at(-1));
    deletes.push(id);
    return { result: cleanupFails ? 'pending' : 'ok' };
  });
  t.mock.method(globalThis, 'fetch', async (url: URL) => {
    assert.equal(url.hostname, 'res.cloudinary.com');
    assert.match(url.pathname, /\/v11\/f2s\/diagnostics\/profile-face-preflight-/);
    switch (delivery) {
      case 'http': return new Response('PRIVATE_SERVER_MESSAGE', { status: 403 });
      case 'wrong-mime': return new Response('PRIVATE_SERVER_MESSAGE', { headers: { 'Content-Type': 'text/html' } });
      case 'corrupt-jpeg': return new Response('PRIVATE_PHOTO_BYTES', { headers: { 'Content-Type': 'image/jpeg' } });
      case 'network': throw new Error('PRIVATE_NETWORK_ERROR');
      case 'blank': return new Response(new Uint8Array(encode({
        width: 192, height: 192, data: Buffer.alloc(192 ** 2 * 4, 180),
      }, 85).data), { headers: { 'Content-Type': 'image/jpeg' } });
      case 'too-large': return new Response(new Uint8Array(photo), {
        headers: { 'Content-Type': 'image/jpeg', 'Content-Length': '1048577' },
      });
      default: return new Response(new Uint8Array(photo), { headers: { 'Content-Type': 'image/jpeg' } });
    }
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

  metadataFails = false;
  cleanupFails = false;
  const expected = [
    ['http', 'delivery-http', 403],
    ['wrong-mime', 'delivery-mime'],
    ['corrupt-jpeg', 'jpeg-decode'],
    ['network', 'delivery-connect'],
    ['blank', 'face-criteria'],
    ['too-large', 'delivery-size'],
  ] as const;
  for (const [mode, substage, httpStatus] of expected) {
    delivery = mode;
    await runPreflight();
    assert.deepEqual(logs.at(-1), {
      status: 'failed', stage: 'positive', substage, cleanup: 'ok',
      ...(httpStatus !== undefined ? { httpStatus } : {}),
    });
  }

  version = undefined;
  delivery = 'normal';
  await runPreflight();
  assert.deepEqual(logs.at(-1), { status: 'failed', stage: 'positive', substage: 'version', cleanup: 'ok' });
  assert.deepEqual(deletes, assets);
  assert.doesNotMatch(JSON.stringify(logs), /PRIVATE_|https?:|profile-face-preflight-/);
});
