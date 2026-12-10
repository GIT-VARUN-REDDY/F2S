import assert from 'node:assert/strict';
import { once } from 'node:events';
import test from 'node:test';
import mongoose from 'mongoose';

const uri = process.env.PAIRZEE_TEST_MONGO;
test('email code signs in the same account, starts new onboarding, and cannot be reused',
  { skip: !uri, timeout: 30_000 }, async (t) => {
  assert.ok(uri);
  assert.equal(new URL(uri).hostname, '127.0.0.1', 'Use only disposable local Mongo');
  Object.assign(process.env, {
    NODE_ENV: 'test', LOG_LEVEL: 'silent', MONGODB_URI: uri,
    CLOUDINARY_CLOUD_NAME: 'test', CLOUDINARY_API_KEY: 'test', CLOUDINARY_API_SECRET: 'test',
    JWT_ACCESS_SECRET: 'fixture-only-access-secret-never-deploy',
    JWT_REFRESH_SECRET: 'fixture-only-refresh-secret-never-deploy',
    WORKER_SHARED_SECRET: 'fixture-only-worker-secret-never-deploy',
    BREVO_API_KEY: 'test-key', FROM_EMAIL: 'no-reply@example.test',
    ADMIN_EMAILS: 'staff@example.test',
  });

  const { createApp } = await import('../src/app');
  const { User } = await import('../src/models/User');
  const { EmailSignInChallenge } = await import('../src/lib/email-sign-in');
  const { Pair } = await import('../src/models/Pair');
  await mongoose.connect(uri, {
    dbName: 'pairzee_email_sign_in_test_' + process.pid + '_' + Date.now(), serverSelectionTimeoutMS: 4_000,
  });
  const server = createApp().listen(0, '127.0.0.1');
  t.after(async () => {
    await new Promise<void>((resolve, reject) => server.close(err => err ? reject(err) : resolve()));
    await mongoose.connection.dropDatabase();
    await mongoose.disconnect();
  });
  await Promise.all([User.init(), EmailSignInChallenge.init()]);
  if (!server.listening) await once(server, 'listening');
  const address = server.address();
  assert.ok(address && typeof address === 'object');

  // Mail is intercepted in this process. No real address or provider call.
  const captured = new Map<string, string>();
  let sends = 0;
  const realFetch = globalThis.fetch;
  t.mock.method(globalThis, 'fetch', async (...args: Parameters<typeof realFetch>) => {
    const [input, init] = args;
    if (input !== 'https://api.brevo.com/v3/smtp/email') return realFetch(input, init);
    const msg = JSON.parse(String(init?.body));
    const code = msg.htmlContent.match(/>([0-9]{6})<\/p>/)?.[1];
    assert.ok(code);
    captured.set(msg.to[0].email, code);
    sends++;
    return new Response(null, { status: 201 });
  });

  const req = (path: string, body?: object, access?: string) =>
    fetch('http://127.0.0.1:' + address.port + '/api/auth/' + path, {
      method: body ? 'POST' : 'GET',
      headers: {
        'Content-Type': 'application/json', 'X-Client-Platform': 'mobile',
        ...(access ? { Authorization: 'Bearer ' + access } : {}),
      }, body: body ? JSON.stringify(body) : undefined,
    });
  const start = (email: string) => req('email/start', { email });
  const verify = (email: string, code: string) => req('email/verify', { email, code });

  const oldEmail = 'returning@example.test';
  const user = await User.create({ name: 'Returning', email: oldEmail, onboarded: true, passwordHash: 'old-hash-fixture' });
  const partner = await User.create({ name: 'Partner', email: 'partner@example.test' });
  const pair = await Pair.create({ members: [user._id, partner._id] });
  await User.updateOne({ _id: user._id }, { $set: { pairId: pair._id } });
  const responses = await Promise.all([start(' Returning@Example.Test '), start(oldEmail)]);
  for (const response of responses) {
    assert.equal(response.status, 200);
    assert.equal(response.headers.get('cache-control'), 'no-store');
    assert.deepEqual(await response.json(), { ok: true, resendAfterSeconds: 60 });
  }
  assert.equal(sends, 1); // concurrent request does not email twice
  const oldCode = captured.get(oldEmail)!;
  const oldProofs = await Promise.all([verify(oldEmail, oldCode), verify(oldEmail, oldCode)]);
  assert.deepEqual(oldProofs.map(p => p.status).sort(), [200, 400]);
  const oldLogin = await oldProofs.find(p => p.ok)!.json() as { user: { id: string; pairId: string }; tokens: { accessToken: string } };
  assert.equal(oldLogin.user.id, user.id);
  assert.equal(oldLogin.user.pairId, pair.id);
  assert.equal((await req('me', undefined, oldLogin.tokens.accessToken)).status, 200);
  assert.equal((await User.findById(user._id).select('+passwordHash'))?.passwordHash, 'old-hash-fixture');

  const newEmail = 'new@example.test';
  assert.equal((await start(newEmail)).status, 200);
  assert.equal(await User.findOne({ email: newEmail }), null);
  const newResult = await verify(newEmail, captured.get(newEmail)!);
  assert.equal(newResult.status, 200);
  const registration = await newResult.json() as { user: { email: string; onboarded: boolean; role: string } };
  assert.equal(registration.user.email, newEmail);
  assert.equal(registration.user.onboarded, false);
  assert.equal(registration.user.role, 'user');

  const pendingEmail = 'pending@example.test';
  const pending = await User.create({ email: pendingEmail, name: 'Pending',
    emailVerified: false, passwordHash: 'unverified-pass-fixture' });
  await start(pendingEmail);
  const claimed = await verify(pendingEmail, captured.get(pendingEmail)!);
  assert.equal(claimed.status, 200);
  assert.equal((await claimed.json() as { user: { id: string } }).user.id, pending.id);
  const secured = await User.findById(pending.id).select('+passwordHash');
  assert.equal(secured?.emailVerified, true);
  assert.equal(secured?.passwordHash, null);

  const limitedEmail = 'limited@example.test';
  await start(limitedEmail);
  const right = captured.get(limitedEmail)!;
  const different = right === '000000' ? '111111' : '000000';
  const wrongs = await Promise.all(Array.from({length: 5}, () => verify(limitedEmail, different)));
  assert.deepEqual(wrongs.map(w => w.status), [400, 400, 400, 400, 400]);
  assert.equal((await verify(limitedEmail, right)).status, 400);
  assert.equal(await User.findOne({ email: limitedEmail }), null);

  const staffEmail = 'staff@example.test';
  await User.create({ name: 'Staff', email: staffEmail, role: 'admin' });
  assert.equal((await start(staffEmail)).status, 200);
  assert.equal((await verify(staffEmail, captured.get(staffEmail)!)).status, 403);
  const saved = await EmailSignInChallenge.find({}).lean();
  assert.ok(saved.every(row => /^[0-9a-f]{64}$/.test(row._id)));
  assert.ok(saved.every(row => row.used ? row.codeHash === '' || row.expiresAt < new Date() : /^[0-9a-f]{64}$/.test(row.codeHash)));
});
