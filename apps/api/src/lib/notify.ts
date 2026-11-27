import type { Types } from 'mongoose';
import type { NotificationType } from '@twyne/shared';
import { logger } from '../config/logger';
import { Notification } from '../models/Content';
import { User } from '../models/User';
import { emitToUser, isUserOnline } from '../realtime/bus';
import { sendPush, type PushPayload } from './push';
import { toNotification } from './serialize';

interface NotifyOptions {
  actorId?: Types.ObjectId | string | null;
  data?: Record<string, unknown>;
  push?: PushPayload;
}

/**
 * Persists a notification, delivers it live to every open tab, and falls back to Web Push
 * when the person has no open connection. Never throws — notifications are best-effort.
 */
export async function notify(userId: Types.ObjectId | string, type: NotificationType, opts: NotifyOptions = {}) {
  try {
    const doc = await Notification.create({
      user: userId,
      type,
      actor: opts.actorId ?? null,
      data: opts.data ?? {},
    });
    const actor = opts.actorId ? await User.findById(opts.actorId).select('name photos verification').lean() : null;
    emitToUser(String(userId), 'notification:new', toNotification(doc.toObject(), actor));

    if (opts.push && !(await isUserOnline(String(userId)))) {
      void sendPush(String(userId), opts.push);
    }
    return doc;
  } catch (err) {
    logger.error({ err, userId, type }, 'notify failed');
    return null;
  }
}
