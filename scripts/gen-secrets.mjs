/** Prints fresh random secrets for .env.  node scripts/gen-secrets.mjs */
import { randomBytes } from 'node:crypto';

const secret = () => randomBytes(48).toString('base64url');

console.log(`JWT_ACCESS_SECRET=${secret()}`);
console.log(`JWT_REFRESH_SECRET=${secret()}`);
console.log(`WORKER_SHARED_SECRET=${secret()}`);
console.log(`TURN_SECRET=${secret()}`);
console.log('\nWeb push keys (optional):  npx web-push generate-vapid-keys');
