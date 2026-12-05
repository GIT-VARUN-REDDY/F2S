import { Schema, model, type Types } from 'mongoose';

interface GrowthAnswer {
  choice: number;
  guess: number;
  submittedAt: Date;
}
const answerSchema = new Schema<GrowthAnswer>(
  { choice: { type: Number, required: true }, guess: { type: Number, required: true },
    submittedAt: { type: Date, required: true } }, { _id: false },
);
interface GrowthRoundRecord {
  pair: Types.ObjectId;
  day: string;
  left: GrowthAnswer | null;
  right: GrowthAnswer | null;
  purgeAt: Date;
}
const roundSchema = new Schema<GrowthRoundRecord>({
  pair: { type: Schema.Types.ObjectId, required: true },
  day: { type: String, required: true },
  left: { type: answerSchema, default: null },
  right: { type: answerSchema, default: null },
  purgeAt: { type: Date, required: true },
});
roundSchema.index({ pair: 1, day: 1 }, { unique: true });
roundSchema.index({ purgeAt: 1 }, { expireAfterSeconds: 0 });
export const GrowthRound = model<GrowthRoundRecord>('GrowthRound', roundSchema);

interface GrowthInviteRecord {
  owner: Types.ObjectId;
  digest: string;
  active: boolean;
  issuedAt: Date;
  expiresAt: Date;
  redeemedAt?: Date;
  request?: Types.ObjectId;
  pairedAt?: Date;
  purgeAt: Date;
}
const inviteSchema = new Schema<GrowthInviteRecord>({
  owner: { type: Schema.Types.ObjectId, required: true },
  digest: { type: String, required: true },
  active: { type: Boolean, required: true },
  issuedAt: { type: Date, required: true },
  expiresAt: { type: Date, required: true },
  redeemedAt: Date,
  request: Schema.Types.ObjectId,
  pairedAt: Date,
  purgeAt: { type: Date, required: true },
});
inviteSchema.index({ digest: 1 }, { unique: true });
inviteSchema.index({ owner: 1 }, { unique: true, partialFilterExpression: { active: true } });
inviteSchema.index({ issuedAt: 1 });
inviteSchema.index({ request: 1 }, { sparse: true });
inviteSchema.index({ purgeAt: 1 }, { expireAfterSeconds: 0 });
export const GrowthInvite = model<GrowthInviteRecord>('GrowthInvite', inviteSchema);

interface GrowthMilestoneRecord {
  pair: Types.ObjectId;
  pairedAt: Date;
  activated: boolean;
  day7Left: boolean;
  day7Right: boolean;
  purgeAt: Date;
}
const milestoneSchema = new Schema<GrowthMilestoneRecord>({
  pair: { type: Schema.Types.ObjectId, required: true, unique: true },
  pairedAt: { type: Date, required: true, index: true },
  activated: { type: Boolean, default: false },
  day7Left: { type: Boolean, default: false },
  day7Right: { type: Boolean, default: false },
  purgeAt: { type: Date, required: true },
});
milestoneSchema.index({ purgeAt: 1 }, { expireAfterSeconds: 0 });
export const GrowthMilestone = model<GrowthMilestoneRecord>('GrowthMilestone', milestoneSchema);
