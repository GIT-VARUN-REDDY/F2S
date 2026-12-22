import assert from 'node:assert/strict';
import { once } from 'node:events';
import test from 'node:test';

test('Android HTTP routes expose recoverable auth and readiness responses', async () => {
  Object.assign(process.env, {
    NODE_ENV: 'test',
    LOG_LEVEL: 'silent',
    MONGODB_URI: 'mongodb://127.0.0.1:27017/pairzee_contract_test',
    CLOUDINARY_CLOUD_NAME: 'test',
    CLOUDINARY_API_KEY: 'test',
    CLOUDINARY_API_SECRET: 'test',
    JWT_ACCESS_SECRET: 'test-access-secret-not-for-deploy-000',
    JWT_REFRESH_SECRET: 'test-refresh-secret-not-for-deploy-00',
    WORKER_SHARED_SECRET: 'test-worker-secret-not-for-deploy-000',
    GOOGLE_CLIENT_ID: 'test.apps.googleusercontent.com',
  });
  const { createApp } = await import('../src/app');
  const server = createApp().listen(0, '127.0.0.1');
  try {
    await once(server, 'listening');
    const address = server.address();
    assert.ok(address && typeof address === 'object');
    const request = (path: string, method = 'GET') =>
      fetch(`http://127.0.0.1:${address.port}/api${path}`, {
        method,
        headers: { 'X-Client-Platform': 'mobile' },
      });

    const google = await request('/auth/google/config');
    assert.equal(google.status, 200);
    assert.deepEqual(await google.json(), { clientId: 'test.apps.googleusercontent.com' });

    const session = await request('/auth/me');
    assert.equal(session.status, 401);
    assert.equal(typeof ((await session.json()) as { error: { code?: string; message?: string } }).error.message, 'string');

    const refresh = await request('/auth/refresh', 'POST');
    assert.equal(refresh.status, 401);
    assert.equal(((await refresh.json()) as { error: { code?: string; message?: string } }).error.code, 'NO_REFRESH');

    const discover = await request('/discover?gender=female');
    assert.equal(discover.status, 401);
    assert.equal(typeof ((await discover.json()) as { error: { code?: string; message?: string } }).error.message, 'string');

    const health = await request('/health');
    assert.equal(health.status, 503);
    assert.equal(((await health.json()) as { ok: boolean }).ok, false);
  } finally {
    await new Promise<void>((resolve, reject) =>
      server.close((error) => error ? reject(error) : resolve()),
    );
  }
});
