import { Schema, model, type Types } from 'mongoose';
import { REPORT_REASON_IDS } from '@f2s/shared';

/** A skip, wave or heart from one user to another. Skips expire so people resurface. */
export interface ISwipe {
  _id: Types.ObjectId;
  from: Types.ObjectId;
  to: Types.ObjectId;
  action: 'skip' | 'wave' | 'heart';
  createdAt: Date;
}
const swipeSchema = new Schema<ISwipe>(
  {
    from: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    to: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    action: { type: String, enum: ['skip', 'wave', 'heart'], required: true },
  },
  { timestamps: { createdAt: true, updatedAt: false } },
);
swipeSchema.index({ from: 1, to: 1 }, { unique: true });
swipeSchema.index({ to: 1, createdAt: -1 });
swipeSchema.index({ from: 1, action: 1, createdAt: -1, _id: -1 });
swipeSchema.index({ createdAt: 1 }, { expireAfterSeconds: 14 * 86400, partialFilterExpression: { action: 'skip' } });
export const Swipe = model<ISwipe>('Swipe', swipeSchema);

/* ------------------------------------------------------------------ */

export interface IBlock {
  _id: Types.ObjectId;
  blocker: Types.ObjectId;
  blocked: Types.ObjectId;
  createdAt: Date;
}
const blockSchema = new Schema<IBlock>(
  {
    blocker: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    blocked: { type: Schema.Types.ObjectId, ref: 'User', required: true },
  },
  { timestamps: { createdAt: true, updatedAt: false } },
);
blockSchema.index({ blocker: 1, blocked: 1 }, { unique: true });
blockSchema.index({ blocked: 1 });
export const Block = model<IBlock>('Block', blockSchema);

/* ------------------------------------------------------------------ */

export interface IReport {
  _id: Types.ObjectId;
  reporter: Types.ObjectId;
  target: Types.ObjectId;
  reason: string;
  details: string;
  status: 'open' | 'reviewed';
  createdAt: Date;
}
const reportSchema = new Schema<IReport>(
  {
    reporter: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    target: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    reason: { type: String, enum: [...REPORT_REASON_IDS], required: true },
    details: { type: String, default: '', maxlength: 500 },
    status: { type: String, enum: ['open', 'reviewed'], default: 'open' },
  },
  { timestamps: { createdAt: true, updatedAt: false } },
);
reportSchema.index({ target: 1, createdAt: -1 });
reportSchema.index({ status: 1, createdAt: -1 });
export const Report = model<IReport>('Report', reportSchema);

/* ------------------------------------------------------------------ */

export interface IRefreshToken {
  _id: Types.ObjectId;
  user: Types.ObjectId;
  tokenHash: string;
  expiresAt: Date;
  revokedAt?: Date | null;
  userAgent?: string;
  ip?: string;
  createdAt: Date;
}
const refreshSchema = new Schema<IRefreshToken>(
  {
    user: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    tokenHash: { type: String, required: true },
    expiresAt: { type: Date, required: true },
    revokedAt: { type: Date, default: null },
    userAgent: { type: String, maxlength: 300 },
    ip: { type: String, maxlength: 64 },
  },
  { timestamps: { createdAt: true, updatedAt: false } },
);
refreshSchema.index({ tokenHash: 1 }, { unique: true });
refreshSchema.index({ user: 1 });
refreshSchema.index({ expiresAt: 1 }, { expireAfterSeconds: 0 });
export const RefreshToken = model<IRefreshToken>('RefreshToken', refreshSchema);
