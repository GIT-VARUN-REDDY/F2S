import { Schema, model, type HydratedDocument, type Types } from 'mongoose';
import type { StreakAnchor, YourTurnStreakState } from '../lib/your-turn-streak';

export interface IHangout {
  revision: Types.ObjectId;
  activity: 'call' | 'watch' | 'play';
  startsAt: Date;
  proposedBy: Types.ObjectId;
  status: 'pending' | 'accepted';
}
const hangoutSchema = new Schema<IHangout>({
  revision: { type: Schema.Types.ObjectId, required: true },
  activity: { type: String, enum: ['call', 'watch', 'play'], required: true },
  startsAt: { type: Date, required: true },
  proposedBy: { type: Schema.Types.ObjectId, required: true },
  status: { type: String, enum: ['pending', 'accepted'], required: true },
}, { _id: false });

const streakAnchorSchema = new Schema<StreakAnchor>({
  lastDay: { type: Number, default: null },
  run: { type: Number, required: true, min: 0 },
  best: { type: Number, required: true, min: 0 },
}, { _id: false });
const yourTurnStreakSchema = new Schema<YourTurnStreakState>({
  revision: { type: String, required: true },
  anchor: { type: streakAnchorSchema, required: true },
  recentCompletedDays: { type: [Number], default: [], validate: (days: number[]) => days.length <= 8 },
}, { _id: false });

export interface IPair {
  _id: Types.ObjectId;
  members: [Types.ObjectId, Types.ObjectId];
  status: 'active' | 'ended';
  stats: {
    games: number;
    /** userId → wins */
    wins: Record<string, number>;
    streak: { userId: Types.ObjectId | null; count: number };
  };
  hangout?: IHangout | null;
  /** Pair-scoped daily-task completion counters; no drawing content. */
  yourTurnStreak?: YourTurnStreakState | null;
  endedAt?: Date | null;
  endedBy?: Types.ObjectId | null;
  createdAt: Date;
  updatedAt: Date;
}
export type PairDoc = HydratedDocument<IPair>;

const pairSchema = new Schema<IPair>(
  {
    members: { type: [Schema.Types.ObjectId], ref: 'User', required: true },
    status: { type: String, enum: ['active', 'ended'], default: 'active' },
    stats: {
      games: { type: Number, default: 0 },
      wins: { type: Schema.Types.Mixed, default: () => ({}) },
      streak: {
        userId: { type: Schema.Types.ObjectId, default: null },
        count: { type: Number, default: 0 },
      },
    },
    hangout: { type: hangoutSchema, default: undefined },
    yourTurnStreak: { type: yourTurnStreakSchema, default: undefined },
    endedAt: { type: Date, default: null },
    endedBy: { type: Schema.Types.ObjectId, default: null },
  },
  { timestamps: true, minimize: false },
);
pairSchema.index({ members: 1, status: 1 });
// Ended pairs are only kept briefly for abuse investigations.
pairSchema.index({ endedAt: 1 }, { expireAfterSeconds: 60 * 60 * 24 * 30, partialFilterExpression: { status: 'ended' } });

export const Pair = model<IPair>('Pair', pairSchema);

/* ------------------------------------------------------------------ */

export interface IPairRequest {
  _id: Types.ObjectId;
  from: Types.ObjectId;
  to: Types.ObjectId;
  message: string;
  growthInvite: boolean;
  status: 'pending' | 'accepted' | 'declined' | 'cancelled';
  respondedAt?: Date | null;
  expiresAt: Date;
  createdAt: Date;
}
export type PairRequestDoc = HydratedDocument<IPairRequest>;

const FOURTEEN_DAYS = 14 * 24 * 60 * 60 * 1000;

const pairRequestSchema = new Schema<IPairRequest>(
  {
    from: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    to: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    message: { type: String, default: '', maxlength: 140 },
    growthInvite: { type: Boolean, default: false },
    status: { type: String, enum: ['pending', 'accepted', 'declined', 'cancelled'], default: 'pending' },
    respondedAt: { type: Date, default: null },
    expiresAt: { type: Date, default: () => new Date(Date.now() + FOURTEEN_DAYS) },
  },
  { timestamps: { createdAt: true, updatedAt: false } },
);
pairRequestSchema.index({ from: 1, to: 1 }, { unique: true, partialFilterExpression: { status: 'pending' } });
pairRequestSchema.index({ to: 1, status: 1, createdAt: -1 });
pairRequestSchema.index({ from: 1, status: 1, createdAt: -1 });
pairRequestSchema.index({ expiresAt: 1 }, { expireAfterSeconds: 0 });

export const PairRequest = model<IPairRequest>('PairRequest', pairRequestSchema);
