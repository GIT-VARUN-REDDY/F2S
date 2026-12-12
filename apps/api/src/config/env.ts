import { config as loadEnv } from 'dotenv';
import { z } from 'zod';

loadEnv({ path: ['.env', '../../.env'] });

const bool = z
  .enum(['true', 'false', '1', '0'])
  .transform((v) => v === 'true' || v === '1');

function isQueueKey(value: string): boolean {
  if (/^[0-9a-fA-F]{64}$/.test(value)) return true;
  return /^[A-Za-z0-9+/]{43}=$/.test(value) &&
    Buffer.from(value, 'base64').length === 32 &&
    Buffer.from(value, 'base64').toString('base64') === value;
}

const schema = z
  .object({
    NODE_ENV: z.enum(['development', 'test', 'production']).default('development'),
    PORT: z.coerce.number().int().default(4000),
    LOG_LEVEL: z.enum(['fatal', 'error', 'warn', 'info', 'debug', 'trace', 'silent']).default('info'),

    MONGODB_URI: z.string().min(1),
    REDIS_URL: z.string().optional(),
    // Keep disabled until a matching repair-capable app is publicly available.
    PROFILE_FACE_GATE_ENABLED: bool.default('false'),
    PROFILE_FACE_PREFLIGHT: bool.default('false'),
    DISCOVER_SELFIE_ENABLED: bool.default('false'),
    DISCOVER_SELFIE_ENFORCED: bool.default('false'),
    DISCOVER_SELFIE_PILOT_ACCOUNTS: z.string().trim().regex(/^(?:[a-f0-9]{24}(?:,[a-f0-9]{24})*)?$/i).default(''),
    CHAT_DELIVERY_PREVIEW: bool.optional(),
    /** Irreversible: expires existing notifications and legacy chat rows after 24h. */
    CHAT_NOTIFICATION_RETENTION_24H: bool.default('false'),
    /** Opt-in bounded encrypted chat mailbox. Never enable with the preview flag. */
    CHAT_OFFLINE_DELIVERY: bool.optional(),
    CHAT_OFFLINE_QUEUE_KEY: z.string().refine(isQueueKey, 'Expected 32 bytes encoded in hex or standard base64').optional(),

    /** Growth pilot stays off until explicitly enabled. Pair challenge reminders are not sent. */
    GROWTH_PILOT_ENABLED: bool.default('false'),
    GROWTH_MATCHING_STARTS_AT: z.string().datetime({ offset: true }).optional(),
    GROWTH_MATCHING_ENDS_AT: z.string().datetime({ offset: true }).optional(),

    /** Comma-separated list of allowed browser origins, e.g. https://find2some.vercel.app,http://localhost:5173 */
    CLIENT_URL: z.string().default('http://localhost:5173'),

    JWT_ACCESS_SECRET: z.string().min(32, 'JWT_ACCESS_SECRET must be at least 32 characters'),
    JWT_REFRESH_SECRET: z.string().min(32, 'JWT_REFRESH_SECRET must be at least 32 characters'),
    ACCESS_TTL_MIN: z.coerce.number().int().min(1).default(60),
    REFRESH_TTL_DAYS: z.coerce.number().int().min(1).default(7),

    COOKIE_DOMAIN: z.string().optional(),
    COOKIE_SAMESITE: z.enum(['lax', 'strict', 'none']).default('lax'),
    COOKIE_SECURE: bool.optional(),

    CLOUDINARY_CLOUD_NAME: z.string().min(1),
    CLOUDINARY_API_KEY: z.string().min(1),
    CLOUDINARY_API_SECRET: z.string().min(1),
    /** e.g. "aws_rek" or "webpurify". Requires the matching Cloudinary add-on. */
    CLOUDINARY_MODERATION: z.string().optional(),

    GOOGLE_CLIENT_ID: z.string().optional(),
    /** Server-side only; enables the authorization-code redirect flow. Never expose it to the web build. */
    GOOGLE_CLIENT_SECRET: z.string().optional(),

    DISABLE_WEB_PUSH: bool.optional(),
    ENABLE_NATIVE_ANDROID_CALL_V2: bool.optional(),
    // The global switch and a bounded allowlist are required unless stable
    // rollout is explicitly enabled after real-device verification.
    NATIVE_ANDROID_CALL_V2_ALLOW_ALL_ENROLLED: bool.optional(),
    NATIVE_ANDROID_CALL_V2_ACCOUNT_IDS: z.string().trim().default('').refine(
      (value) => !value || (value.split(',').length <= 20 &&
        value.split(',').every((id) => /^[a-f0-9]{24}$/i.test(id.trim()))),
      'Expected up to 20 comma-separated account IDs',
    ),
    VAPID_PUBLIC_KEY: z.string().optional(),
    VAPID_PRIVATE_KEY: z.string().optional(),
    VAPID_SUBJECT: z.string().default('mailto:hello@find2some.app'),
    /** Optional Firebase service-account JSON for native Android/iOS FCM HTTP v1 push notifications. */
    FIREBASE_SERVICE_ACCOUNT_JSON: z.string().optional(),
    /** Optional Cloudflare Turnstile secret for strict anti-bot challenge verification on web auth routes. */
    TURNSTILE_SECRET_KEY: z.string().optional(),

    /** Public URL of the browser worker (what the client connects to). */
    WORKER_URL: z.string().default('http://localhost:4100'),
    /** URL the API uses to reach the worker's internal endpoints (defaults to WORKER_URL). */
    WORKER_INTERNAL_URL: z.string().optional(),
    WORKER_SHARED_SECRET: z.string().min(32, 'WORKER_SHARED_SECRET must be at least 32 characters'),

    STUN_URLS: z.string().default('stun:stun.l.google.com:19302,stun:stun1.l.google.com:19302'),
    TURN_URLS: z.string().optional(),
    /** coturn `static-auth-secret` (use-auth-secret mode). */
    TURN_SECRET: z.string().optional(),

    ADMIN_EMAILS: z.string().default(''),
    TRUST_PROXY: z.coerce.number().int().min(0).default(1),

    BREVO_API_KEY: z.string().optional(),
    FROM_EMAIL: z.string().optional(),
    FROM_NAME: z.string().default('Pairzee'),
  })
  .superRefine((v, ctx) => {
    if (v.DISCOVER_SELFIE_ENFORCED && (!v.DISCOVER_SELFIE_ENABLED || v.DISCOVER_SELFIE_PILOT_ACCOUNTS)) {
      ctx.addIssue({ code: 'custom', path: ['DISCOVER_SELFIE_ENFORCED'], message: 'Global enforcement requires globally available selfie verification.' });
    }
    if (v.NODE_ENV === 'production' && v.CHAT_DELIVERY_PREVIEW) {
      ctx.addIssue({ code: 'custom', message: 'Chat delivery preview is not allowed in production', path: ['CHAT_DELIVERY_PREVIEW'] });
    }
    if (v.CHAT_OFFLINE_DELIVERY && (!v.CHAT_OFFLINE_QUEUE_KEY || v.CHAT_DELIVERY_PREVIEW)) {
      ctx.addIssue({ code: 'custom', message: 'Offline chat requires its own queue key and cannot run with preview enabled', path: ['CHAT_OFFLINE_DELIVERY'] });
    }
    if (Boolean(v.GROWTH_MATCHING_STARTS_AT) !== Boolean(v.GROWTH_MATCHING_ENDS_AT) ||
      (v.GROWTH_MATCHING_STARTS_AT && v.GROWTH_MATCHING_ENDS_AT &&
        Date.parse(v.GROWTH_MATCHING_STARTS_AT) >= Date.parse(v.GROWTH_MATCHING_ENDS_AT))) {
      ctx.addIssue({ code: 'custom', message: 'Set both matching times in chronological order or omit both', path: ['GROWTH_MATCHING_ENDS_AT'] });
    }
    if (v.COOKIE_SAMESITE === 'none' && v.COOKIE_SECURE === false) {
      ctx.addIssue({ code: 'custom', message: 'SameSite=None requires Secure cookies', path: ['COOKIE_SECURE'] });
    }
  });

const parsed = schema.safeParse(process.env);
if (!parsed.success) {
  const details = parsed.error.issues.map((i) => `${i.path.join('.')}: ${i.message}`).join('; ');
  if (process.env.VERCEL) {
    throw new Error(`Invalid environment configuration: ${details}`);
  }
  // eslint-disable-next-line no-console
  console.error('\nInvalid environment configuration:\n');
  for (const issue of parsed.error.issues) {
    // eslint-disable-next-line no-console
    console.error(`  • ${issue.path.join('.')}: ${issue.message}`);
  }
  // eslint-disable-next-line no-console
  console.error('\nCopy .env.example to .env and fill in the values.\n');
  process.exit(1);
}

const raw = parsed.data;
const isProd = raw.NODE_ENV === 'production';

const vercelOrigins = [
  process.env.VERCEL_URL,
  process.env.VERCEL_PROJECT_PRODUCTION_URL,
  process.env.VERCEL ? 'find2some.vercel.app' : undefined,
]
  .filter((u): u is string => Boolean(u))
  .map((u) => `https://${u.replace(/^https?:\/\//, '').replace(/\/$/, '')}`);

const configuredOrigins = raw.CLIENT_URL.split(',').map((s) => s.trim().replace(/\/$/, '')).filter(Boolean);
const clientOrigins = Array.from(new Set([...configuredOrigins, ...vercelOrigins]));
const primaryClientUrl =
  (configuredOrigins[0] && !configuredOrigins[0].includes('localhost')
    ? configuredOrigins[0]
    : vercelOrigins[1] ?? vercelOrigins[0] ?? configuredOrigins[0]) ?? 'http://localhost:5173';

export const env = {
  ...raw,
  isProd,
  clientOrigins,
  primaryClientUrl,
  cookieSecure: raw.COOKIE_SECURE ?? isProd,
  adminEmails: raw.ADMIN_EMAILS.split(',').map((s) => s.trim().toLowerCase()).filter(Boolean),
  stunUrls: raw.STUN_URLS.split(',').map((s) => s.trim()).filter(Boolean),
  turnUrls: (raw.TURN_URLS ?? '').split(',').map((s) => s.trim()).filter(Boolean),
  pushEnabled: !raw.DISABLE_WEB_PUSH && Boolean(raw.VAPID_PUBLIC_KEY && raw.VAPID_PRIVATE_KEY),
  fcmEnabled: Boolean(raw.FIREBASE_SERVICE_ACCOUNT_JSON?.trim()),
  emailEnabled: Boolean(raw.BREVO_API_KEY && raw.FROM_EMAIL),
};

export type Env = typeof env;
