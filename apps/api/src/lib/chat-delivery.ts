import { createCipheriv, createDecipheriv, randomBytes } from 'node:crypto';
import { Schema, Types, model } from 'mongoose';
import type { ChatSendPayload, MessageDTO } from '@f2s/shared';
import { env } from '../config/env';
import { Pair } from '../models/Pair';
import { isUserOnline } from '../realtime/bus';
import { conflict } from './errors';
import { createMissingIndexes } from './database-indexes';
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
  sealed?: string;
  removed: boolean;
  readAt?: Date;
  /** Account IDs only; the bounded reaction set contains no message text. */
  reactionBy?: Record<string, string>;
}

const queue = new Schema<Delivery>({
  pairId: {type: String, required: true},
  senderId: {type: String, required: true},
  clientId: {type: String, required: true},
  expiresAt: {type: Date, required: true},
  message: {type: Schema.Types.Mixed},
  sealed: {type: String},
  removed: {type: Boolean, default: false},
  readAt: {type: Date},
  reactionBy: {type: Schema.Types.Mixed},
}, { collection: 'chat_delivery_preview' });
queue.index({expiresAt: 1}, {expireAfterSeconds: 0});
queue.index({pairId: 1, senderId: 1, clientId: 1}, {unique: true});
queue.index({pairId: 1, removed: 1, _id: -1});
const PreviewChatDelivery = model<Delivery>('ChatDeliveryPreview', queue);
export const OfflineChatDelivery = model<Delivery>('ChatDelivery', queue.clone(), 'chat_delivery');
const ChatDelivery = env.CHAT_OFFLINE_DELIVERY ? OfflineChatDelivery : PreviewChatDelivery;
const offlineEnabled = env.CHAT_OFFLINE_DELIVERY || env.CHAT_DELIVERY_PREVIEW;
const queueKey = env.CHAT_OFFLINE_QUEUE_KEY && Buffer.from(
  env.CHAT_OFFLINE_QUEUE_KEY,
  /^[0-9a-fA-F]{64}$/.test(env.CHAT_OFFLINE_QUEUE_KEY) ? 'hex' : 'base64',
);
const rowAad = (id: string, pairId: string) => Buffer.from(`pairzee:chat:v1:${id}:${pairId}`);
function seal(dto: MessageDTO) {
  if (!env.CHAT_OFFLINE_DELIVERY) return { message: dto };
  const iv = randomBytes(12);
  const cipher = createCipheriv('aes-256-gcm', queueKey!, iv);
  cipher.setAAD(rowAad(dto.id, dto.pairId));
  const ciphertext = Buffer.concat([cipher.update(JSON.stringify(dto), 'utf8'), cipher.final()]);
  return { sealed: Buffer.concat([iv, cipher.getAuthTag(), ciphertext]).toString('base64') };
}

function openPayload(row: Pick<Delivery, '_id' | 'pairId' | 'sealed' | 'message'>): MessageDTO | undefined {
  if (!env.CHAT_OFFLINE_DELIVERY) return row.message;
  if (!row.sealed) return;
  try {
    const data = Buffer.from(row.sealed, 'base64');
    const decipher = createDecipheriv('aes-256-gcm', queueKey!, data.subarray(0, 12));
    decipher.setAAD(rowAad(String(row._id), row.pairId));
    decipher.setAuthTag(data.subarray(12, 28));
    return JSON.parse(Buffer.concat([decipher.update(data.subarray(28)), decipher.final()]).toString('utf8')) as MessageDTO;
  } catch {
    logger.error('Encrypted chat row could not be read');
    return undefined;
  }
}

const DAY_MS = 24 * 60 * 60 * 1000;

// Live-only mode does not create a mailbox or store content. Keep a small,
// bounded record of recent IDs so those events can still be authorized.
const liveActions = new Map<string, {
  pairId: string;
  senderId: string;
  expiresAt: number;
  reactionBy: Record<string, string>;
  readAt?: string;
}>();
function rememberLive(dto: MessageDTO, senderId: string) {
  if (liveActions.size >= 4096) {
    const oldest = liveActions.keys().next().value;
    if (oldest) liveActions.delete(oldest);
  }
  liveActions.set(dto.id, {
    pairId: dto.pairId, senderId, expiresAt: Date.now() + DAY_MS, reactionBy: {},
  });
}
function liveRow(pairId: string, id: string) {
  const row = liveActions.get(id);
  if (!row || row.pairId !== pairId || row.expiresAt <= Date.now()) return;
  return row;
}

function open(row: Pick<Delivery, '_id' | 'pairId' | 'sealed' | 'message' | 'readAt' | 'reactionBy'>): MessageDTO | undefined {
  const dto = openPayload(row);
  if (!dto) return;
  const reactions: Record<string, string[]> = {};
  for (const [userId, reaction] of Object.entries(row.reactionBy ?? {})) {
    (reactions[reaction] ??= []).push(userId);
  }
  return {...dto, readAt: row.readAt?.toISOString() ?? dto.readAt, reactions};
}

const objectId = /^[a-f0-9]{24}$/i;
export const chatReactions = new Set(['❤️', '👍', '😂', '😮', '😢', '🔥', '👏', '🎉', '😍', '💯', '👎', '🙏']);

export async function markChatRead(pairId: string, senderId: string, id: string) {
  if (!objectId.test(id)) return;
  const now = new Date();
  const live = liveRow(pairId, id);
  if (live?.senderId === senderId) {
    live.readAt ??= now.toISOString();
    return live.readAt;
  }
  if (!offlineEnabled) return;
  const filter = {pairId, senderId, removed: false, expiresAt: {$gt: now}};
  const message = await ChatDelivery.findOne({...filter, _id: id}).select('readAt').lean();
  if (!message) return;
  // A receipt is cumulative, but only for this partner's active, earlier messages.
  await ChatDelivery.updateMany({...filter, _id: {$lte: message._id}, readAt: null}, {$set: {readAt: now}});
  return (message.readAt ?? now).toISOString();
}

export async function reactToChat(pairId: string, userId: string, id: string, emoji: string) {
  if (!objectId.test(id) || !objectId.test(userId) || !chatReactions.has(emoji)) return;
  const live = liveRow(pairId, id);
  if (live) {
    if (live.reactionBy[userId] === emoji) {
      delete live.reactionBy[userId];
      return {reaction: null};
    }
    live.reactionBy[userId] = emoji;
    return {reaction: emoji};
  }
  if (!offlineEnabled) return;
  const key = `reactionBy.${userId}`;
  const after = await ChatDelivery.findOneAndUpdate(
    {_id: id, pairId, removed: false, expiresAt: {$gt: new Date()}},
    [{$set: {[key]: {$cond: [{$eq: [`$${key}`, emoji]}, '$$REMOVE', emoji]}}}],
    {new: true, projection: {reactionBy: 1}},
  ).lean();
  if (!after) return;
  return {reaction: after.reactionBy?.[userId] ?? null};
}

let offlineIndexes: Promise<unknown> | undefined;
export async function ensureOfflineChatIndexes() {
  if (!env.CHAT_OFFLINE_DELIVERY) return;
  // Never accept encrypted messages without the expiry and retry indexes.
  await (offlineIndexes ??= createMissingIndexes(ChatDelivery).catch((error) => {
    offlineIndexes = undefined;
    throw error;
  }));
}

export async function activeChatPartner(pairId: string, senderId: string): Promise<string> {
  const pair = await Pair.findOne({_id: pairId, status: 'active', members: senderId})
    .select('members').lean();
  const partner = pair?.members.find((m) => String(m) !== senderId);
  if (!partner) throw conflict('This pair is no longer active', 'PAIR_ENDED');
  return String(partner);
}

export async function prepareChat(pairId: string, senderId: string, partnerId: string, payload: ChatSendPayload) {
  if (!env.CHAT_OFFLINE_DELIVERY && (!env.CHAT_DELIVERY_PREVIEW || payload.kind !== 'text')) {
    if (!(await isUserOnline(partnerId))) throw conflict('Your partner is offline. This message was not sent.', 'PARTNER_OFFLINE');
    const dto = buildChatMessageDTO(pairId, senderId, payload);
    rememberLive(dto, senderId);
    return { dto, fresh: true };
  }

  if (!payload.clientId && env.CHAT_DELIVERY_PREVIEW) {
    throw conflict('This preview requires a message ID. Update the test app.', 'CLIENT_ID_REQUIRED');
  }
  if (env.CHAT_OFFLINE_DELIVERY) await ensureOfflineChatIndexes();
  else await ChatDelivery.init(); // Preview also needs the unique retry index.
  const dto = buildChatMessageDTO(pairId, senderId, payload);
  const key = {pairId, senderId, clientId: payload.clientId ?? dto.id};
  // Queued messages never retain copied quote text or trusted fields from the client.
  const quoteId = payload.replyTo?.id;
  delete dto.replyTo;
  const prior = async () => {
    const saved = await ChatDelivery.findOne(key).lean();
    if (!saved) return null;
    if (saved.removed || saved.expiresAt.getTime() <= Date.now()) {
      throw conflict('That message is no longer available. Start a new message to resend.', 'EXPIRED_MESSAGE');
    }
    const message = open(saved);
    if (!message) throw conflict('That message is no longer available.', 'EXPIRED_MESSAGE');
    return { dto: message, fresh: false };
  };
  const existing = await prior();
  if (existing) return existing;
  if (quoteId && /^[a-f\d]{24}$/i.test(quoteId)) {
    const source = await ChatDelivery.exists({
      _id: quoteId, pairId, removed: false, expiresAt: {$gt: new Date()},
    });
    if (source) dto.replyToId = String(source._id);
  }
  try {
    await ChatDelivery.create({...key, _id: dto.id, ...seal(dto), expiresAt: new Date(Date.now() + DAY_MS)});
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
  return { dto, fresh: true };
}

export async function previewChatPage(pairId: string, limit: number, before?: string) {
  if (!offlineEnabled) return {items: [], hasMore: false, unread: 0};
  const rows = await ChatDelivery.find({
    pairId, expiresAt: {$gt: new Date()}, removed: false,
    ...(before ? {_id: {$lt: before}} : {}),
  }).sort({_id: -1}).limit(limit + 1).lean();
  const page = rows.slice(0, limit);
  const items = page.flatMap((row) => { const message = open(row); return message ? [message] : []; });
  const hasMore = rows.length > limit;
  return {items, hasMore, unread: 0, deliveryPreview: true, nextCursor: hasMore && page.length ? String(page.at(-1)!._id) : undefined};
}

/** Stored messages can only be changed by their sender. Other messages are live-only. */
export async function mutateQueuedText(pairId: string, senderId: string, id: string, text?: string, editedAt?: string) {
  const live = liveRow(pairId, id);
  if (live && live.senderId !== senderId) return false;
  if (live && text === undefined) liveActions.delete(id);
  if (!offlineEnabled || !Types.ObjectId.isValid(id)) return true;
  const row = await ChatDelivery.findOne({_id: id, pairId}).lean();
  if (!row) return true;
  if (row.senderId !== senderId || row.removed || row.expiresAt.getTime() <= Date.now()) return false;
  const filter = {_id: id, pairId, senderId, removed: false, expiresAt: {$gt: new Date()}};
  if (text === undefined) {
    const result = await ChatDelivery.updateOne(filter, {$unset: {message: 1, sealed: 1}, $set: {removed: true}});
    return result.matchedCount === 1;
  }
  const message = openPayload(row);
  if (!message || message.kind !== 'text') return false;
  const result = await ChatDelivery.updateOne(filter, {$set: seal({...message, text, editedAt})});
  return result.matchedCount === 1;
}

export async function clearPreviewChat(pairId: string) {
  for (const [id, row] of liveActions) if (row.pairId === pairId) liveActions.delete(id);
  // Clear former production rows even when the flag has since been disabled.
  await OfflineChatDelivery.deleteMany({pairId});
  if (env.CHAT_DELIVERY_PREVIEW) await PreviewChatDelivery.deleteMany({pairId});
}

export function androidChatNotificationBody(dto: Pick<MessageDTO, 'kind' | 'text'>): string | undefined {
  switch (dto.kind) {
    case 'text': {
      // Remove bidi overrides and flatten whitespace/control characters. Count Unicode
      // code points so a truncated preview does not split a surrogate pair.
      const normalized = dto.text.replace(/[\u202a-\u202e\u2066-\u2069]/gu, '')
        .replace(/[\p{Cc}\s]+/gu, ' ').trim();
      const chars = Array.from(normalized);
      return (chars.length > 160 ? chars.slice(0, 159).join('').trimEnd() + '…' : normalized) || undefined;
    }
    case 'image': return 'Sent a photo';
    case 'voice': return 'Sent a voice note';
    case 'sticker': return 'Sent a sticker';
    case 'gif': return 'Sent a GIF';
    default: return undefined;
  }
}

export function alertQueuedChat(partnerId: string, dto: MessageDTO) {
  const preview = androidChatNotificationBody(dto);
  const senderId = dto.senderId;
  // Legacy/common/web transports still receive only the generic body.
  void sendPush(partnerId, {
    title: 'New Pairzee message',
    body: 'Open Pairzee to read your message.',
    url: '/pair',
    tag: `chat:${dto.id}`,
    channelId: 'messages',
    eventId: dto.id,
    expiresAt: Date.parse(dto.createdAt) + DAY_MS,
    data: {type: 'chat', senderId: dto.senderId ?? '', pairId: dto.pairId},
  }, () => true, {
    webOnlyIfOffline: true,
    ...(preview && senderId ? {
      androidChatPreview: {
        body: preview,
        stillPaired: async () => Boolean(await Pair.exists({
          _id: dto.pairId, status: 'active', members: {$all: [senderId, partnerId]},
        })),
      },
    } : {}),
  }).catch(() => logger.warn('Chat push dispatch failed'));
}
