import { Types } from 'mongoose';
import type { ChatSendPayload, MessageDTO } from '@f2s/shared';
import { chatImageUrl, voiceUrl } from '../config/cloudinary';
import type { IMessage } from '../models/Content';
import { emitToPair } from '../realtime/bus';

export function toMessageDTO(m: IMessage): MessageDTO {
  const dto: MessageDTO = {
    id: String(m._id),
    pairId: String(m.pair),
    senderId: m.sender ? String(m.sender) : null,
    kind: m.kind,
    text: m.text ?? '',
    createdAt: new Date(m.createdAt).toISOString(),
    readAt: m.readAt ? new Date(m.readAt).toISOString() : null,
  };
  if (m.clientId) dto.clientId = m.clientId;
  if (m.media?.publicId) {
    dto.media = {
      kind: m.media.kind,
      publicId: m.media.publicId,
      url: m.media.kind === 'voice' ? voiceUrl(m.media.publicId) : chatImageUrl(m.media.publicId),
      width: m.media.width,
      height: m.media.height,
      duration: m.media.duration,
    };
  }
  if (m.game?.type === 'pong') {
    // Keep historical records without exposing an actionable retired invite.
    dto.kind = 'system';
    dto.text = 'Game invite no longer available';
  } else if (m.game?.type) {
    dto.game = { type: m.game.type, status: m.game.status };
  }
  return dto;
}

/** Builds an in-memory MessageDTO without persisting to MongoDB (browser stores chat history). */
export function buildChatMessageDTO(pairId: string, senderId: string, p: ChatSendPayload): MessageDTO {
  const dto: MessageDTO = {
    id: new Types.ObjectId().toString(),
    pairId,
    senderId,
    kind: p.kind,
    text: p.kind === 'text' || p.kind === 'sticker' || p.kind === 'gif' ? p.text : '',
    createdAt: new Date().toISOString(),
    readAt: null,
    ...(p.clientId ? { clientId: p.clientId } : {}),
    ...(p.replyTo ? { replyTo: p.replyTo } : {}),
  };
  if (p.kind === 'image') {
    dto.media = {
      kind: 'image',
      publicId: p.media.publicId,
      url: chatImageUrl(p.media.publicId),
      width: p.media.width,
      height: p.media.height,
    };
  } else if (p.kind === 'voice') {
    dto.media = {
      kind: 'voice',
      publicId: p.media.publicId,
      url: voiceUrl(p.media.publicId),
      duration: p.media.duration,
    };
  }
  return dto;
}

export async function postSystemMessage(pairId: Types.ObjectId | string, text: string): Promise<MessageDTO> {
  const dto: MessageDTO = {
    id: new Types.ObjectId().toString(),
    pairId: String(pairId),
    senderId: null,
    kind: 'system',
    text,
    createdAt: new Date().toISOString(),
    readAt: null,
  };
  emitToPair(String(pairId), 'chat:message', dto);
  return dto;
}
