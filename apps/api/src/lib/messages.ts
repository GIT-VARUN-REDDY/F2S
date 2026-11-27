import type { Types } from 'mongoose';
import type { MessageDTO } from '@twyne/shared';
import { chatImageUrl, voiceUrl } from '../config/cloudinary';
import { Message, type IMessage } from '../models/Content';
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
  if (m.game?.type) dto.game = { type: m.game.type, status: m.game.status };
  return dto;
}

export async function postSystemMessage(pairId: Types.ObjectId | string, text: string): Promise<MessageDTO> {
  const doc = await Message.create({ pair: pairId, sender: null, kind: 'system', text });
  const dto = toMessageDTO(doc.toObject());
  emitToPair(String(pairId), 'chat:message', dto);
  return dto;
}
