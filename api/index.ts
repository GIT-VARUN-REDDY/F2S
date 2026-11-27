import type { IncomingMessage, ServerResponse } from 'node:http';

type ServerlessHandler = (req: IncomingMessage, res: ServerResponse) => Promise<void>;
let modPromise: Promise<{ default: ServerlessHandler }> | null = null;

export default async function handler(req: IncomingMessage, res: ServerResponse) {
  try {
    // @ts-expect-error Built during Vercel buildCommand by tsup
    modPromise ??= import('../apps/api/dist/serverless.js') as Promise<{ default: ServerlessHandler }>;
    const mod = await modPromise;
    return await mod.default(req, res);
  } catch (err) {
    modPromise = null;
    const message = err instanceof Error ? err.message : 'Internal server error';
    res.statusCode = 500;
    res.setHeader('Content-Type', 'application/json');
    res.end(JSON.stringify({ error: { code: 'SERVER_ERROR', message } }));
  }
}
