import { env } from '../config/env';
import { logger } from '../config/logger';

/** Tells the browser worker to tear down a pair's session (e.g. the pair ended). Best effort. */
export async function closeWorkerSession(pairId: string): Promise<void> {
  const base = (env.WORKER_INTERNAL_URL ?? env.WORKER_URL).replace(/\/$/, '');
  try {
    await fetch(`${base}/internal/sessions/${pairId}/close`, {
      method: 'POST',
      headers: { 'x-worker-secret': env.WORKER_SHARED_SECRET },
      signal: AbortSignal.timeout(3000),
    });
  } catch (err) {
    logger.debug({ err, pairId }, 'browser worker unreachable while closing session');
  }
}
