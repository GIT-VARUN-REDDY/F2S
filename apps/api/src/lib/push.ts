import { createSign } from 'node:crypto';
import webpush from 'web-push';
import { env } from '../config/env';
import { logger } from '../config/logger';
import { User } from '../models/User';

if (env.pushEnabled) {
  webpush.setVapidDetails(env.VAPID_SUBJECT, env.VAPID_PUBLIC_KEY!, env.VAPID_PRIVATE_KEY!);
}

export type PushChannel = 'pair_requests' | 'reactions' | 'messages' | 'calls' | 'games' | 'general';

export interface PushPayload {
  title: string;
  body: string;
  /** Path on the web/mobile app to open when the notification is tapped. */
  url: string;
  tag?: string;
  /** Optional absolute deadline for short-lived notifications such as calls. */
  expiresAt?: number;
  channelId?: PushChannel;
  data?: Record<string, string>;
}

export function pushTtlSeconds(expiresAt: number | undefined, now = Date.now()): number {
  return expiresAt === undefined
    ? 3600
    : Math.max(0, Math.min(3600, Math.floor((expiresAt - now) / 1000)));
}

interface FirebaseServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
}

let cachedSa: FirebaseServiceAccount | null | undefined;
let fcmAccess: { token: string; expiresAt: number } | null = null;

function serviceAccount(): FirebaseServiceAccount | null {
  if (cachedSa !== undefined) return cachedSa;
  if (!env.FIREBASE_SERVICE_ACCOUNT_JSON?.trim()) {
    cachedSa = null;
    return null;
  }
  try {
    const parsed = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT_JSON) as Partial<FirebaseServiceAccount>;
    if (!parsed.project_id || !parsed.client_email || !parsed.private_key) {
      throw new Error('Missing Firebase service account fields');
    }
    cachedSa = {
      project_id: parsed.project_id,
      client_email: parsed.client_email,
      private_key: parsed.private_key.replace(/\\n/g, '\n'),
    };
  } catch (err) {
    logger.error({ err }, 'Invalid FIREBASE_SERVICE_ACCOUNT_JSON');
    cachedSa = null;
  }
  return cachedSa;
}

function base64url(input: Buffer | string): string {
  return Buffer.from(input)
    .toString('base64')
    .replace(/=/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');
}

async function getFcmAccessToken(sa: FirebaseServiceAccount): Promise<string | null> {
  if (fcmAccess && Date.now() < fcmAccess.expiresAt - 60_000) return fcmAccess.token;

  const now = Math.floor(Date.now() / 1000);
  const header = base64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claimSet = base64url(
    JSON.stringify({
      iss: sa.client_email,
      scope: 'https://www.googleapis.com/auth/firebase.messaging',
      aud: 'https://oauth2.googleapis.com/token',
      iat: now,
      exp: now + 3600,
    }),
  );
  const signingInput = `${header}.${claimSet}`;
  const signer = createSign('RSA-SHA256');
  signer.update(signingInput);
  const signature = base64url(signer.sign(sa.private_key));
  const assertion = `${signingInput}.${signature}`;

  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }),
  });
  if (!res.ok) {
    logger.warn({ status: res.status }, 'Failed to obtain FCM OAuth access token');
    return null;
  }
  const data = (await res.json()) as { access_token?: string; expires_in?: number };
  if (!data.access_token) return null;
  fcmAccess = {
    token: data.access_token,
    expiresAt: Date.now() + (data.expires_in ?? 3600) * 1000,
  };
  return fcmAccess.token;
}

async function sendFcm(userId: string, tokens: Array<{ token: string }>, payload: PushPayload, shouldSend: () => boolean) {
  const sa = serviceAccount();
  if (!sa || !tokens.length) return;
  const accessToken = await getFcmAccessToken(sa);
  if (!accessToken || !shouldSend()) return;
  const ttl = pushTtlSeconds(payload.expiresAt);
  if (ttl === 0) return;

  const endpoint = `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;
  const channelId = payload.channelId ?? 'general';
  const dead: string[] = [];

  await Promise.all(
    tokens.map(async ({ token }) => {
      try {
        const res = await fetch(endpoint, {
          method: 'POST',
          headers: {
            authorization: `Bearer ${accessToken}`,
            'content-type': 'application/json',
          },
          body: JSON.stringify({
            message: {
              token,
              notification: { title: payload.title, body: payload.body },
              data: {
                url: payload.url,
                channelId,
                ...(payload.tag ? { tag: payload.tag } : {}),
                ...(payload.data ?? {}),
              },
              android: {
                priority: 'HIGH',
                ttl: `${ttl}s`,
                notification: {
                  channel_id: channelId,
                  ...(payload.tag ? { tag: payload.tag } : {}),
                },
              },
            },
          }),
        });
        if (!res.ok) {
          const text = await res.text().catch(() => '');
          if (res.status === 404 || text.includes('UNREGISTERED') || text.includes('INVALID_ARGUMENT')) {
            dead.push(token);
          } else {
            logger.warn({ status: res.status, userId }, 'FCM send failed');
          }
        }
      } catch (err) {
        logger.warn({ err, userId }, 'FCM request error');
      }
    }),
  );

  if (dead.length) {
    await User.updateOne({ _id: userId }, { $pull: { fcmTokens: { token: { $in: dead } } } });
  }
}

export async function sendPush(userId: string, payload: PushPayload, shouldSend: () => boolean = () => true): Promise<void> {
  if (!env.pushEnabled && !env.fcmEnabled) return;
  const user = await User.findById(userId).select('+pushSubscriptions +fcmTokens settings').lean();
  if (!user || user.settings?.dnd || !shouldSend()) return;
  const ttl = pushTtlSeconds(payload.expiresAt);
  if (ttl === 0) return;

  const jobs: Promise<unknown>[] = [];

  if (env.pushEnabled && user.pushSubscriptions?.length) {
    const body = JSON.stringify(payload);
    const dead: string[] = [];
    jobs.push(
      Promise.all(
        user.pushSubscriptions.map(async (sub) => {
          try {
            await webpush.sendNotification(sub as unknown as webpush.PushSubscription, body, { TTL: ttl });
          } catch (err) {
            const status = (err as { statusCode?: number }).statusCode;
            if (status === 404 || status === 410) dead.push(sub.endpoint);
            else logger.warn({ err, userId }, 'web push failed');
          }
        }),
      ).then(() => {
        if (dead.length) {
          return User.updateOne({ _id: userId }, { $pull: { pushSubscriptions: { endpoint: { $in: dead } } } });
        }
      }),
    );
  }

  if (env.fcmEnabled && user.fcmTokens?.length) {
    jobs.push(sendFcm(userId, user.fcmTokens, payload, shouldSend));
  }

  await Promise.all(jobs);
}
