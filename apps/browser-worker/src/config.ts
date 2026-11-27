import { z } from 'zod';

// Node ≥ 20.12. Missing files are fine (production passes real environment variables).
for (const file of ['.env', '../../.env']) {
  try {
    process.loadEnvFile(file);
  } catch {
    /* not there */
  }
}

const bool = z.enum(['true', 'false', '1', '0']).transform((v) => v === 'true' || v === '1');

const parsed = z
  .object({
    PORT: z.coerce.number().int().default(4100),
    WORKER_SHARED_SECRET: z.string().min(32, 'WORKER_SHARED_SECRET must be at least 32 characters'),
    /** Comma-separated browser origins allowed to open a stream. */
    CLIENT_URL: z.string().default('http://localhost:5173'),
    MAX_SESSIONS: z.coerce.number().int().min(1).default(8),
    IDLE_MINUTES: z.coerce.number().int().min(1).default(20),
    JPEG_QUALITY: z.coerce.number().int().min(30).max(90).default(62),
    /** Lets the browser reach localhost / private ranges. For local development only. */
    ALLOW_PRIVATE_NETWORK: bool.default('false'),
    /** Needed when Chromium runs as root inside a container. */
    CHROMIUM_NO_SANDBOX: bool.default('false'),
    NODE_ENV: z.string().default('development'),
  })
  .safeParse(process.env);

if (!parsed.success) {
  console.error('\nInvalid browser-worker configuration:\n');
  for (const i of parsed.error.issues) console.error(`  • ${i.path.join('.')}: ${i.message}`);
  process.exit(1);
}

export const config = {
  ...parsed.data,
  origins: parsed.data.CLIENT_URL.split(',').map((s) => s.trim().replace(/\/$/, '')).filter(Boolean),
};

if (config.NODE_ENV === 'production' && config.ALLOW_PRIVATE_NETWORK) {
  console.error('ALLOW_PRIVATE_NETWORK must not be enabled in production.');
  process.exit(1);
}
