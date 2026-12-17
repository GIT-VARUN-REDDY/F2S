import { Schema, model, type HydratedDocument, type Types } from 'mongoose';
import { MESSAGE_KINDS, NOTIFICATION_TYPES, GAME_TYPES, type MessageKind, type NotificationType, type GameType } from '@f2s/shared';

export interface INotification {
  _id: Types.ObjectId;
  user: Types.ObjectId;
  type: NotificationType;
  actor?: Types.ObjectId | null;
  data: Record<string, unknown>;
  readAt?: Date | null;
  createdAt: Date;
  retentionExpiresAt?: Date;
}
const notificationSchema = new Schema<INotification>(
  {
    user: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    type: { type: String, enum: [...NOTIFICATION_TYPES], required: true },
    actor: { type: Schema.Types.ObjectId, ref: 'User', default: null },
    data: { type: Schema.Types.Mixed, default: () => ({}) },
    readAt: { type: Date, default: null },
    retentionExpiresAt: { type: Date, default: undefined },
  },
  { timestamps: { createdAt: true, updatedAt: false }, minimize: false },
);
notificationSchema.index({ user: 1, createdAt: -1 });
notificationSchema.index({ user: 1, readAt: 1 });
notificationSchema.index({ createdAt: 1 }, { expireAfterSeconds: 90 * 86400 });
notificationSchema.index({ retentionExpiresAt: 1 }, { expireAfterSeconds: 0, sparse: true });
export const Notification = model<INotification>('Notification', notificationSchema);

/* ------------------------------------------------------------------ */

export interface IMessage {
  _id: Types.ObjectId;
  pair: Types.ObjectId;
  sender?: Types.ObjectId | null;
  kind: MessageKind;
  text: string;
  media?: { kind: 'image' | 'voice'; publicId: string; width?: number; height?: number; duration?: number } | null;
  game?: { type: GameType | 'pong'; status: 'pending' | 'accepted' | 'declined' } | null;
  clientId?: string;
  readAt?: Date | null;
  createdAt: Date;
  retentionExpiresAt?: Date;
}
export type MessageDoc = HydratedDocument<IMessage>;

const messageSchema = new Schema<IMessage>(
  {
    pair: { type: Schema.Types.ObjectId, ref: 'Pair', required: true },
    sender: { type: Schema.Types.ObjectId, ref: 'User', default: null },
    kind: { type: String, enum: [...MESSAGE_KINDS], required: true },
    text: { type: String, default: '', maxlength: 1000 },
    media: {
      type: new Schema(
        {
          kind: { type: String, enum: ['image', 'voice'] },
          publicId: String,
          width: Number,
          height: Number,
          duration: Number,
        },
        { _id: false },
      ),
      default: undefined,
    },
    game: {
      type: new Schema(
        {
          type: { type: String, enum: [...GAME_TYPES, 'pong'] },
          status: { type: String, enum: ['pending', 'accepted', 'declined'] },
        },
        { _id: false },
      ),
      default: undefined,
    },
    clientId: { type: String, default: undefined },
    readAt: { type: Date, default: null },
    retentionExpiresAt: { type: Date, default: undefined },
  },
  { timestamps: { createdAt: true, updatedAt: false } },
);
messageSchema.index({ pair: 1, createdAt: -1 });
messageSchema.index({ createdAt: 1 });
messageSchema.index({ retentionExpiresAt: 1 }, { expireAfterSeconds: 0, sparse: true });
messageSchema.index({ pair: 1, sender: 1, readAt: 1 });
messageSchema.index(
  { pair: 1, sender: 1, clientId: 1 },
  { unique: true, partialFilterExpression: { clientId: { $type: 'string' } } },
);
export const Message = model<IMessage>('Message', messageSchema);
