import { spawn } from 'node:child_process';
import { randomBytes, createPrivateKey } from 'node:crypto';
import { mkdtemp } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { createServer } from 'node:http';
import net from 'node:net';

const host = 'pairzee-push-qa.onrender.com';
const project = 'pairzee-push-qa-59766';
if (process.env.RENDER === 'true' && process.env.RENDER_EXTERNAL_HOSTNAME !== host) {
  throw new Error('Refusing to start test database on another Render service.');
}
const port = Number(process.env.PORT ?? 4000);
if (!Number.isInteger(port) || port < 1 || port > 65535) throw new Error('Invalid port');
const loginSecret = process.env.PAIRZEE_QA_LOGIN_SECRET;
function senderIssue(raw) {
  if (!raw?.trim()) return 'missing-json';
  let key;
  try { key = JSON.parse(raw); } catch { return 'invalid-json'; }
  if (key?.type !== 'service_account') return 'not-service-account';
  if (key.project_id !== project) return 'wrong-project';
  if (typeof key.client_email !== 'string' ||
      !key.client_email.endsWith('@' + project + '.iam.gserviceaccount.com')) return 'wrong-sender';
  if (key.token_uri !== 'https://oauth2.googleapis.com/token') return 'wrong-token-uri';
  try {
    return createPrivateKey(key.private_key).asymmetricKeyType === 'rsa' ? null : 'invalid-private-key';
  } catch {
    return 'invalid-private-key';
  }
}

const senderProblem = senderIssue(process.env.FIREBASE_SERVICE_ACCOUNT_JSON);
const loginProblem = typeof loginSecret !== 'string' || loginSecret.length < 32;
if (senderProblem || loginProblem) {
  console.warn('QA startup incomplete: firebase=' + (senderProblem ?? 'valid-format') +
    '; login=' + (loginProblem ? 'missing-or-too-short' : 'valid-length'));
  createServer((req, res) => {
    const health = req.method === 'GET' && req.url === '/api/health';
    res.writeHead(health ? 200 : 503, { 'content-type': 'application/json', 'cache-control': 'no-store' });
    res.end(JSON.stringify({ ok: false, mode: 'qa-setup', ready: false }));
  }).listen(port, '0.0.0.0', () => console.log('QA shell ready; isolated sender and test account setup incomplete.'));
} else {
  const db = await mkdtemp(join(tmpdir(), 'pairzee-qa-'));
  const mongo = spawn('/usr/local/bin/mongod', [
    '--bind_ip', '127.0.0.1', '--port', '27017', '--dbpath', db,
    '--wiredTigerCacheSizeGB', '0.25', '--setParameter', 'diagnosticDataCollectionEnabled=false',
  ], {stdio: ['ignore', 'ignore', 'inherit']});
  let shuttingDown = false;
  let api;
  const stop = (code) => {
    if (shuttingDown) return;
    shuttingDown = true;
    api?.kill('SIGTERM');
    mongo.kill('SIGTERM');
    setTimeout(() => process.exit(code), 9_000).unref();
  };
  process.on('SIGTERM', () => stop(0));
  process.on('SIGINT', () => stop(0));
  mongo.once('error', () => stop(1));
  mongo.once('exit', () => shuttingDown ? process.exit(0) : stop(1));
  const ready = () => new Promise((resolve) => {
    const socket = net.connect({ host: '127.0.0.1', port: 27017 });
    socket.once('connect', () => { socket.destroy(); resolve(true); });
    socket.once('error', () => { socket.destroy(); resolve(false); });
  });
  let bound = false;
  for (let attempt = 0; attempt < 45 && !shuttingDown; attempt++) {
    if (await ready()) { bound = true; break; }
    await new Promise((resolve) => setTimeout(resolve, 500));
  }
  if (!bound) stop(1);
  else {
    const secret = () => randomBytes(32).toString('hex');
    api = spawn(process.execPath, ['--max-old-space-size=160', 'apps/api/dist/index.js'], {
      stdio: 'inherit',
      env: {
        PATH: process.env.PATH, HOME: process.env.HOME, PORT: String(port), NODE_ENV: 'production',
        MONGODB_URI: 'mongodb://127.0.0.1:27017/pairzee_push_qa', PAIRZEE_QA_FIREBASE_PROJECT: project,
        PAIRZEE_QA_LOGIN_SECRET: loginSecret, FIREBASE_SERVICE_ACCOUNT_JSON: process.env.FIREBASE_SERVICE_ACCOUNT_JSON,
        JWT_ACCESS_SECRET: secret(), JWT_REFRESH_SECRET: secret(), WORKER_SHARED_SECRET: secret(),
        CHAT_OFFLINE_DELIVERY: 'true', CHAT_OFFLINE_QUEUE_KEY: secret(), ENABLE_NATIVE_ANDROID_CALL_V2: 'true',
        DISABLE_WEB_PUSH: 'true', GROWTH_PILOT_ENABLED: 'false',
        CLOUDINARY_CLOUD_NAME: 'unused-test', CLOUDINARY_API_KEY: 'unused-test', CLOUDINARY_API_SECRET: 'unused-test',
        CLIENT_URL: 'https://' + host, COOKIE_SECURE: 'true',
      },
    });
    api.once('error', () => stop(1));
    api.once('exit', (code) => stop(code || 0));
  }
}
