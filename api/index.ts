import type { IncomingMessage, ServerResponse } from 'node:http';

type ServerlessHandler = (req: IncomingMessage, res: ServerResponse) => Promise<void>;
let modPromise: Promise<{ default: ServerlessHandler }> | null = null;

export default async function handler(req: IncomingMessage, res: ServerResponse) {
  // This is the download website's API adapter, not the Android service.
  // Old web bundles and bookmarks must not retain a same-origin account API.
  const path = (req.url ?? '').split('?')[0];
  if (req.method !== 'POST' || path !== '/api/auth/reset-password') {
    res.statusCode = 410;
    res.setHeader('Cache-Control', 'no-store');
    res.setHeader('Content-Type', 'application/json');
    res.end(JSON.stringify({ error: { code: 'ANDROID_ONLY', message: 'Use Pairzee for Android.' } }));
    return;
  }
  res.setHeader('Cache-Control', 'no-store');
  try {
    const target = '../apps/api/dist/serverless.js';
    modPromise ??= import(target) as Promise<{ default: ServerlessHandler }>;
    const mod = await modPromise;
    return await mod.default(req, res);
  } catch {
    modPromise = null;
    const message = 'Password recovery is temporarily unavailable. Please try again.';
    res.statusCode = 500;
    res.setHeader('Content-Type', 'application/json');
    res.end(JSON.stringify({ error: { code: 'SERVER_ERROR', message } }));
  }
}
