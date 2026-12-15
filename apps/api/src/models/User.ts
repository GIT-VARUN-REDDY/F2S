import { Schema, model, type HydratedDocument, type Types } from 'mongoose';
import { GENDERS, MOOD_IDS, VERIFICATION_STATES, type Gender, type MoodId, type VerificationStatus } from '@f2s/shared';
import { newInviteCode } from '../lib/ids';

export interface IPhoto {
  publicId: string;
  width: number;
  height: number;
  /** Server-set revision of a cleared face-presence check for this asset. */
  faceCheckRevision?: number;
  selfieMatchRevision?: number;
}

export type SelfieJob = {
  id: string;
  photoId: string;
  state: 'pending' | 'verified' | 'rejected' | 'retry';
  deadline: Date;
  message?: string;
};

export interface IUser {
  _id: Types.ObjectId;
  email: string;
  passwordHash?: string | null;
  googleId?: string | null;
  name: string;
  dob?: Date | null;
  gender?: Gender | null;
  lookingFor: Gender[];
  interests: string[];
  bio: string;
  city: string;
  location?: { type: 'Point'; coordinates: [number, number] } | null;
  photos: IPhoto[];
  selfieJob?: SelfieJob;
  mood?: MoodId | null;
  onboarded: boolean;
  discoverable: boolean;
  pairId?: Types.ObjectId | null;
  inviteCode: string;
  referredBy?: Types.ObjectId | null;
  role: 'user' | 'admin';
  emailVerified: boolean;
  verificationToken?: string;
  verificationCode?: string;
  verificationTokenExpiry?: Date | null;
  verificationAttempts: number;
  verificationSentAt?: Date | null;
  resetToken?: string;
  resetTokenExpiry?: Date | null;
  resetSentAt?: Date | null;
  verification: {
    status: VerificationStatus;
    selfiePublicId?: string | null;
    submittedAt?: Date | null;
    reviewedAt?: Date | null;
  };
  settings: { dnd: boolean };
  pushSubscriptions: Array<{ endpoint: string; keys: { p256dh: string; auth: string } }>;
  fcmTokens: Array<{ token: string; platform: 'android' | 'ios'; updatedAt: Date }>;
  dailyPick?: { date: string; userId: Types.ObjectId } | null;
  activity?: {
    firstOpenAt: Date;
    lastSeenAt: Date;
    lastPage: string;
    opens: number;
    recentOpens: Date[];
    returnedDay1: boolean;
    returnedDay7: boolean;
  };
  isOnline: boolean;
  lastActiveAt: Date;
  createdAt: Date;
  updatedAt: Date;
}

export type UserDoc = HydratedDocument<IUser>;

const photoSchema = new Schema<IPhoto>(
  { publicId: { type: String, required: true }, width: Number, height: Number, faceCheckRevision: Number, selfieMatchRevision: Number },
  { _id: false },
);

const pointSchema = new Schema(
  {
    type: { type: String, enum: ['Point'], required: true },
    coordinates: { type: [Number], required: true },
  },
  { _id: false },
);

const userSchema = new Schema<IUser>(
  {
    email: { type: String, required: true, lowercase: true, trim: true, maxlength: 254 },
    passwordHash: { type: String, default: null, select: false },
    googleId: { type: String, default: undefined },
    name: { type: String, required: true, trim: true, maxlength: 40 },
    dob: { type: Date, default: null },
    gender: { type: String, enum: [...GENDERS], default: null },
    lookingFor: { type: [String], enum: [...GENDERS], default: [] },
    interests: { type: [String], default: [] },
    bio: { type: String, default: '', maxlength: 300 },
    city: { type: String, default: '', maxlength: 80 },
    location: { type: pointSchema, default: undefined },
    photos: { type: [photoSchema], default: [] },
    selfieJob: {
      type: new Schema<SelfieJob>({
        id: { type: String, required: true },
        photoId: { type: String, required: true },
        state: { type: String, enum: ['pending', 'verified', 'rejected', 'retry'], required: true },
        deadline: { type: Date, required: true },
        message: { type: String, maxlength: 220 },
      }, { _id: false }),
      select: false,
      default: undefined,
    },
    mood: { type: String, enum: [...MOOD_IDS], default: null },
    onboarded: { type: Boolean, default: false },
    discoverable: { type: Boolean, default: true },
    pairId: { type: Schema.Types.ObjectId, ref: 'Pair', default: null },
    inviteCode: { type: String, required: true, default: newInviteCode },
    referredBy: { type: Schema.Types.ObjectId, ref: 'User', default: null },
    role: { type: String, enum: ['user', 'admin'], default: 'user' },
    emailVerified: { type: Boolean, default: true },
    verificationToken: { type: String, default: '', select: false },
    verificationCode: { type: String, default: '', select: false },
    verificationTokenExpiry: { type: Date, default: null, select: false },
    verificationAttempts: { type: Number, default: 0, select: false },
    verificationSentAt: { type: Date, default: null, select: false },
    resetToken: { type: String, default: '', select: false },
    resetTokenExpiry: { type: Date, default: null, select: false },
    resetSentAt: { type: Date, default: null, select: false },
    verification: {
      status: { type: String, enum: [...VERIFICATION_STATES], default: 'none' },
      selfiePublicId: { type: String, default: null },
      submittedAt: { type: Date, default: null },
      reviewedAt: { type: Date, default: null },
    },
    settings: { dnd: { type: Boolean, default: false } },
    pushSubscriptions: {
      type: [
        new Schema(
          { endpoint: { type: String, required: true }, keys: { p256dh: String, auth: String } },
          { _id: false },
        ),
      ],
      default: [],
      select: false,
    },
    fcmTokens: {
      type: [
        new Schema(
          {
            token: { type: String, required: true },
            platform: { type: String, enum: ['android', 'ios'], default: 'android' },
            updatedAt: { type: Date, default: Date.now },
          },
          { _id: false },
        ),
      ],
      default: [],
      select: false,
    },
    dailyPick: {
      type: new Schema({ date: String, userId: { type: Schema.Types.ObjectId, ref: 'User' } }, { _id: false }),
      default: undefined,
    },
    activity: {
      type: new Schema({
        firstOpenAt: Date,
        lastSeenAt: Date,
        lastPage: String,
        opens: Number,
        recentOpens: [Date],
        returnedDay1: Boolean,
        returnedDay7: Boolean,
      }, { _id: false }),
      default: undefined,
    },
    isOnline: { type: Boolean, default: false },
    lastActiveAt: { type: Date, default: () => new Date() },
  },
  { timestamps: true },
);

userSchema.index({ email: 1 }, { unique: true });
userSchema.index({ googleId: 1 }, { unique: true, partialFilterExpression: { googleId: { $type: 'string' } } });
userSchema.index({ inviteCode: 1 }, { unique: true });
userSchema.index({ location: '2dsphere' });
userSchema.index({ onboarded: 1, discoverable: 1, pairId: 1, lastActiveAt: -1, _id: -1 });
userSchema.index({ 'activity.lastSeenAt': -1 });
userSchema.index({ createdAt: -1 });
userSchema.index({ 'activity.firstOpenAt': 1 });
userSchema.index({ 'verification.status': 1, 'verification.submittedAt': 1 });

export const User = model<IUser>('User', userSchema);
