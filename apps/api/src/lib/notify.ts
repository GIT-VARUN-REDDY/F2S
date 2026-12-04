import type { Types } from 'mongoose';
import type { NotificationType } from '@f2s/shared';
import { logger } from '../config/logger';
import { Notification } from '../models/Content';
import { User } from '../models/User';
import { emitToUser } from '../realtime/bus';
import { sendPush, type PushPayload } from './push';
import { toNotification } from './serialize';

interface NotifyOptions {
  actorId?: Types.ObjectId | string | null;
  data?: Record<string, unknown>;
  push?: PushPayload;
}

/**
 * Persists a notification, delivers it live, and sends native push independently of socket presence. Never throws — notifications are best-effort.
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

    if (opts.push) {
      const eventId = String(doc._id);
      void sendPush(String(userId), { ...opts.push, eventId, tag: eventId },
        () => true, { webOnlyIfOffline: true })
        .catch(() => logger.warn({ type }, 'Notification push dispatch failed'));
    }
    return doc;
  } catch (err) {
    logger.error({ err, userId, type }, 'notify failed');
    return null;
  }
}
