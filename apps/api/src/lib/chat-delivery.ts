import { Schema, Types, model } from 'mongoose';
import type { ChatSendPayload, MessageDTO } from '@f2s/shared';
import { env } from '../config/env';
import { Pair } from '../models/Pair';
import { isUserOnline } from '../realtime/bus';
import { conflict } from './errors';
import { sendPush } from './push';
import { logger } from '../config/logger';
import { buildChatMessageDTO } from './messages';

interface Delivery {
  _id: Types.ObjectId;
  pairId: string;
  senderId: string;
  clientId: string;
  expiresAt: Date;
  message?: MessageDTO;
  removed: boolean;
}

const queue = new Schema<Delivery>({
  pairId: {type: String, required: true},
  senderId: {type: String, required: true},
  clientId: {type: String, required: true},
  expiresAt: {type: Date, required: true},
  message: {type: Schema.Types.Mixed},
  removed: {type: Boolean, default: false},
}, { collection: 'chat_delivery_preview' });
queue.index({expiresAt: 1}, {expireAfterSeconds: 0});
queue.index({pairId: 1, senderId: 1, clientId: 1}, {unique: true});
queue.index({pairId: 1, removed: 1, _id: -1});
const ChatDelivery = model<Delivery>('ChatDeliveryPreview', queue);
const DAY_MS = 24 * 60 * 60 * 1000;

export async function activeChatPartner(pairId: string, senderId: string): Promise<string> {
  const pair = await Pair.findOne({_id: pairId, status: 'active', members: senderId})
    .select('members').lean();
  const partner = pair?.members.find((m) => String(m) !== senderId);
  if (!partner) throw conflict('This pair is no longer active', 'PAIR_ENDED');
  return String(partner);
}

export async function prepareChat(pairId: string, senderId: string, partnerId: string, payload: ChatSendPayload) {
  const online = await isUserOnline(partnerId);
  if (!env.CHAT_DELIVERY_PREVIEW || payload.kind !== 'text') {
    if (!online) throw conflict('Your partner is offline. This message was not sent.', 'PARTNER_OFFLINE');
    return { dto: buildChatMessageDTO(pairId, senderId, payload), fresh: true, online };
  }

  if (!payload.clientId) throw conflict('This preview requires a message ID. Update the test app.', 'CLIENT_ID_REQUIRED');
  await ChatDelivery.init(); // Ensure the unique index exists before accepting retryable writes.
  const key = {pairId, senderId, clientId: payload.clientId};
  const dto = buildChatMessageDTO(pairId, senderId, payload);
  // Don't retain a quoted copy of a different message that may be deleted later.
  delete dto.replyTo;
  const prior = async () => {
    const saved = await ChatDelivery.findOne(key).lean();
    if (!saved) return null;
    if (saved.removed || !saved.message || saved.expiresAt.getTime() <= Date.now()) {
      throw conflict('That message is no longer available. Start a new message to resend.', 'EXPIRED_MESSAGE');
    }
    return { dto: saved.message, fresh: false, online };
  };
  const existing = await prior();
  if (existing) return existing;
  try {
    await ChatDelivery.create({...key, _id: dto.id, message: dto, expiresAt: new Date(Date.now() + DAY_MS)});
  } catch (error) {
    if ((error as {code?: number})?.code !== 11000) throw error;
    const duplicate = await prior();
    if (!duplicate) throw error;
    return duplicate;
  }
  // An unpair while the queue write was in flight must not leave the text behind.
  try {
    await activeChatPartner(pairId, senderId);
  } catch (error) {
    await ChatDelivery.deleteOne({_id: dto.id, ...key});
    throw error;
  }
  return { dto, fresh: true, online };
}

export async function previewChatPage(pairId: string, limit: number, before?: string) {
  if (!env.CHAT_DELIVERY_PREVIEW) return {items: [], hasMore: false, unread: 0};
  const rows = await ChatDelivery.find({
    pairId, expiresAt: {$gt: new Date()}, removed: false,
    ...(before ? {_id: {$lt: before}} : {}),
  }).sort({_id: -1}).limit(limit + 1).lean();
  const items = rows.slice(0, limit).flatMap((row) => row.message ? [row.message] : []);
  const hasMore = rows.length > limit;
  return {items, hasMore, unread: 0, deliveryPreview: true, nextCursor: hasMore ? items.at(-1)?.id : undefined};
}

/** Stored messages can only be changed by their sender. Other messages are live-only. */
export async function mutateQueuedText(pairId: string, senderId: string, id: string, text?: string, editedAt?: string) {
  if (!env.CHAT_DELIVERY_PREVIEW || !Types.ObjectId.isValid(id)) return true;
  const row = await ChatDelivery.findOne({_id: id, pairId}).select('senderId removed expiresAt').lean();
  if (!row) return true;
  if (row.senderId !== senderId || row.removed || row.expiresAt.getTime() <= Date.now()) return false;
  const result = await ChatDelivery.updateOne({_id: id, pairId, senderId, removed: false}, text === undefined
    ? {$unset: {message: 1}, $set: {removed: true}}
    : {$set: {'message.text': text, 'message.editedAt': editedAt}});
  return result.matchedCount === 1;
}

export async function clearPreviewChat(pairId: string) {
  if (env.CHAT_DELIVERY_PREVIEW) await ChatDelivery.deleteMany({pairId});
}

export function alertQueuedChat(partnerId: string, dto: MessageDTO) {
  void sendPush(partnerId, {
    title: 'New Pairzee message',
    body: 'Open Pairzee to read your message.',
    url: '/pair',
    tag: 'chat',
    channelId: 'messages',
    data: {type: 'chat', senderId: dto.senderId ?? '', pairId: dto.pairId},
  }).catch((err) => logger.debug({err}, 'queued chat push failed'));
}
