import { createHmac } from 'node:crypto';

/**
 * Time-limited TURN credentials for coturn's `use-auth-secret` mode
 * (https://datatracker.ietf.org/doc/html/draft-uberti-behave-turn-rest-00).
 */
export function turnCredentials(secret: string, userId: string, ttlSec = 3600, now = Date.now()) {
  const username = `${Math.floor(now / 1000) + ttlSec}:${userId}`;
  const credential = createHmac('sha1', secret).update(username).digest('base64');
  return { username, credential };
}
