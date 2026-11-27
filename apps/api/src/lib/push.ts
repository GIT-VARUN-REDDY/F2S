import webpush from 'web-push';
import { env } from '../config/env';
import { logger } from '../config/logger';
import { User } from '../models/User';

if (env.pushEnabled) {
  webpush.setVapidDetails(env.VAPID_SUBJECT, env.VAPID_PUBLIC_KEY!, env.VAPID_PRIVATE_KEY!);
}

export interface PushPayload {
  title: string;
  body: string;
  /** Path on the web app to open when the notification is tapped. */
  url: string;
  tag?: string;
}

export async function sendPush(userId: string, payload: PushPayload): Promise<void> {
  if (!env.pushEnabled) return;
  const user = await User.findById(userId).select('+pushSubscriptions settings').lean();
  if (!user || user.settings?.dnd || !user.pushSubscriptions?.length) return;

  const body = JSON.stringify(payload);
  const dead: string[] = [];
  await Promise.all(
    user.pushSubscriptions.map(async (sub) => {
      try {
        await webpush.sendNotification(sub as unknown as webpush.PushSubscription, body, { TTL: 60 * 60 });
      } catch (err) {
        const status = (err as { statusCode?: number }).statusCode;
        if (status === 404 || status === 410) dead.push(sub.endpoint);
        else logger.warn({ err, userId }, 'push failed');
      }
    }),
  );
  if (dead.length) {
    await User.updateOne({ _id: userId }, { $pull: { pushSubscriptions: { endpoint: { $in: dead } } } });
  }
}
