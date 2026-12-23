import { profilePhotoRequired } from './profile-face-policy';
import { createSign } from 'node:crypto';
import webpush from 'web-push';
import { env } from '../config/env';
import { logger } from '../config/logger';
import { FcmDevice, getFcmDevices } from '../models/FcmDevice';
import { isUserOnline } from '../realtime/bus';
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
  eventId?: string;
  /** Optional absolute deadline for short-lived notifications such as calls. */
  expiresAt?: number;
  channelId?: PushChannel;
  nativeCall?: 'ring' | 'dismiss';
  data?: Record<string, string>;
}

export function pushTtlSeconds(expiresAt: number | undefined, now = Date.now(), maxSeconds = 3600): number {
  return expiresAt === undefined
    ? Math.min(3600, maxSeconds)
    : Math.max(0, Math.min(maxSeconds, Math.floor((expiresAt - now) / 1000)));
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
    signal: AbortSignal.timeout(8_000),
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

export function fcmDeviceUnregistered(error: unknown): boolean {
  if (!error || typeof error !== 'object') return false;
  const details = (error as { error?: { details?: unknown } }).error?.details;
  return Array.isArray(details) && details.some((detail) =>
    detail?.['@type'] === 'type.googleapis.com/google.firebase.fcm.v1.FcmError' &&
    detail.errorCode === 'UNREGISTERED');
}

export function nativePushMessage(userId: string, token: string, payload: PushPayload, now = Date.now()) {
  const ttl = pushTtlSeconds(payload.expiresAt, now, payload.channelId === 'messages' ? 24 * 3600 : 3600);
  if (ttl === 0) return null;
  const channelId = payload.channelId ?? 'general';
  // Social-event text can contain profile names or user-supplied notes. Android
  // alerts only direct the signed-in recipient to the authenticated app.
  const social = !['messages', 'calls', 'games'].includes(channelId);
  return {
    token,
    notification: payload.data?.type === 'free_together'
      ? { title: 'Pairzee invitation', body: 'Open Pairzee to see your invitation.' }
      : social
        ? { title: 'New Pairzee activity', body: 'Open Pairzee to view your notification.' }
        : { title: payload.title, body: payload.body },
    data: {
      ...(payload.data ?? {}),
      url: payload.url,
      channelId,
      recipientId: userId,
      expiresAt: String(payload.expiresAt ?? now + ttl * 1000),
      ...(payload.tag ? { tag: payload.tag } : {}),
      ...(payload.eventId ? { eventId: payload.eventId } : {}),
    },
    android: {
      priority: 'HIGH',
      ttl: `${ttl}s`,
      notification: {
        channel_id: channelId,
        visibility: 'PRIVATE',
        ...(payload.tag ? { tag: payload.tag } : {}),
      },
    },
  };
}

type PushDevice = {
  token: string;
  platform?: 'android' | 'ios';
  nativeCallUi?: 1 | 2;
  privateChatPreview?: 1;
};
type AndroidChatPreview = { body: string; stillPaired: () => Promise<boolean> };

function canUseAndroidChatPreview(device: PushDevice, payload: PushPayload) {
  return device.platform === 'android' && device.privateChatPreview === 1 &&
    payload.channelId === 'messages' && payload.data?.type === 'chat' && !payload.nativeCall;
}

export function fcmDeviceMessage(
  userId: string, device: PushDevice, payload: PushPayload, now = Date.now(),
  nativeEnabled = false, androidChatBody?: string,
) {
  const supportsNativeRing = nativeEnabled && device.platform === 'android' && device.nativeCallUi === 2;
  if (payload.nativeCall === 'dismiss' && !supportsNativeRing) return null;
  const base = nativePushMessage(userId, device.token, payload, now);
  if (!base) return null;
  if (androidChatBody && canUseAndroidChatPreview(device, payload)) {
    return {
      ...base,
      android: {
        ...base.android,
        notification: { ...base.android.notification, body: androidChatBody },
      },
    };
  }
  if (!supportsNativeRing || !payload.nativeCall) return base;
  // Android renders ordinary notification payloads before the call handler can
  // add controls. Only send data-only to devices that explicitly enrolled.
  return {
    token: base.token,
    data: {
      ...base.data,
      type: payload.nativeCall === 'ring' ? 'native_call_ring_v2' : 'native_call_dismiss_v2',
    },
    android: { priority: 'HIGH', ttl: base.android.ttl },
  };
}

export function nativeCallCanaryEnabled(
  userId: string, featureFlag: boolean | undefined, allowlist: ReadonlySet<string>,
  allowAllEnrolled = false,
) {
  return featureFlag === true && (allowAllEnrolled || allowlist.has(userId.toLowerCase()));
}

const callCanaryAccounts = new Set(
  env.NATIVE_ANDROID_CALL_V2_ACCOUNT_IDS
    .split(',').map((value) => value.trim().toLowerCase()).filter(Boolean),
);

async function sendFcm(
  userId: string, payload: PushPayload, shouldSend: () => boolean, preview?: AndroidChatPreview,
  stillRelevant?: () => Promise<boolean>,
) {
  const sa = serviceAccount();
  if (!sa || !shouldSend()) return;
  const nativeEnabled = nativeCallCanaryEnabled(
    userId, env.ENABLE_NATIVE_ANDROID_CALL_V2, callCanaryAccounts,
    env.NATIVE_ANDROID_CALL_V2_ALLOW_ALL_ENROLLED === true,
  );
  if (payload.nativeCall === 'dismiss' && !nativeEnabled) return;
  const devices = await getFcmDevices(userId);
  if (payload.nativeCall === 'ring') {
    logger.info({
      devices: devices.length,
      native: nativeEnabled
        ? devices.filter((d) => d.platform === 'android' && d.nativeCallUi === 2).length
        : 0,
    }, 'Call push device lookup');
  }
  if (!devices.length || !shouldSend()) return;
  const accessToken = await getFcmAccessToken(sa);
  if (!accessToken || !shouldSend()) return;

  const endpoint = `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`;
  let previewPairStillActive: Promise<boolean> | undefined;
  await Promise.all(devices.map(async (device) => {
    try {
      if (!shouldSend()) return;
      const claimed = { _id: device._id, user: userId, refreshedAt: device.refreshedAt };
      const usePreview = preview && canUseAndroidChatPreview(device, payload);
      if (usePreview && !await (previewPairStillActive ??= preview.stillPaired())) return;
      if (!await FcmDevice.exists({ ...claimed, expiresAt: { $gt: new Date() } }) || !shouldSend()) return;
      if ((stillRelevant && !await stillRelevant()) || !shouldSend()) return;
      const message = fcmDeviceMessage(
        userId, device, payload, Date.now(), nativeEnabled, usePreview ? preview.body : undefined,
      );
      if (!message) return;
      const res = await fetch(endpoint, {
        method: 'POST',
        headers: {
          authorization: `Bearer ${accessToken}`,
          'content-type': 'application/json',
        },
        body: JSON.stringify({ message }),
        signal: AbortSignal.timeout(8_000),
      });
      if (res.ok && payload.nativeCall === 'ring') {
        logger.info({ transport: 'notification' in message ? 'standard' : 'native-v2' },
          'Call push accepted by Firebase');
      }
      if (!res.ok) {
        const error = await res.json().catch(() => null);
        if (fcmDeviceUnregistered(error)) {
          await FcmDevice.deleteOne(claimed);
        } else {
          // Generic 404/400 can be a project or payload failure, not a dead token.
          logger.warn({ status: res.status, channel: payload.channelId }, 'FCM send failed');
        }
      }
    } catch {
      logger.warn({ channel: payload.channelId }, 'FCM request error');
    }
  }));
}

const SOCIAL_PUSH_CHANNELS = new Set(['calls', 'messages', 'pair_requests', 'reactions', 'games']);

export async function sendPush(
  userId: string,
  payload: PushPayload,
  shouldSend: () => boolean = () => true,
  opts: { webOnlyIfOffline?: boolean; androidChatPreview?: AndroidChatPreview; stillRelevant?: () => Promise<boolean> } = {},
): Promise<void> {
  if (!env.pushEnabled && !env.fcmEnabled) return;
  const guardPhoto = env.PROFILE_FACE_GATE_ENABLED &&
    payload.nativeCall !== 'dismiss' && (SOCIAL_PUSH_CHANNELS.has(payload.channelId ?? '') || payload.data?.type === 'free_together');
  const user = await User.findById(userId)
    .select(guardPhoto ? '+pushSubscriptions settings photos.faceCheckRevision' : '+pushSubscriptions settings')
    .lean();
  if (!user || (guardPhoto && profilePhotoRequired(user)) ||
      (user.settings?.dnd && payload.nativeCall !== 'dismiss') || !shouldSend()) return;
  const ttl = pushTtlSeconds(payload.expiresAt);
  if (ttl === 0) return;
  const jobs: Promise<unknown>[] = [];
  const subscriptions = user.pushSubscriptions;
  if (payload.nativeCall !== 'dismiss' && env.pushEnabled && subscriptions?.length) {
    const body = JSON.stringify(payload);
    const dead: string[] = [];
    jobs.push((async () => {
      if (opts.webOnlyIfOffline && await isUserOnline(userId)) return;
      if (!shouldSend()) return;
      await Promise.all(subscriptions.map(async (sub) => {
        try {
          if ((opts.stillRelevant && !await opts.stillRelevant()) || !shouldSend()) return;
          const remainingTtl = pushTtlSeconds(payload.expiresAt);
          if (!remainingTtl) return;
          await webpush.sendNotification(sub as unknown as webpush.PushSubscription, body, { TTL: remainingTtl });
        } catch (err) {
          const status = (err as { statusCode?: number }).statusCode;
          if (status === 404 || status === 410) dead.push(sub.endpoint);
          else logger.warn({ status }, 'web push failed');
        }
      }));
      if (dead.length) {
        await User.updateOne({ _id: userId }, { $pull: { pushSubscriptions: { endpoint: { $in: dead } } } });
      }
    })());
  }
  if (env.fcmEnabled) jobs.push(sendFcm(userId, payload, shouldSend, opts.androidChatPreview, opts.stillRelevant));
  await Promise.all(jobs);
}
