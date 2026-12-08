import { createHash } from 'node:crypto';
import { Schema, Types, model } from 'mongoose';

interface Device {
  _id: string;
  user: Types.ObjectId;
  token: string;
  platform: 'android' | 'ios';
  nativeCallUi?: 1 | 2;
  privateChatPreview?: 1;
  refreshedAt: Date;
  expiresAt: Date;
}

const schema = new Schema<Device>({
  _id: { type: String, required: true },
  user: { type: Schema.Types.ObjectId, required: true },
  token: { type: String, required: true, select: false },
  platform: { type: String, enum: ['android', 'ios'], required: true },
  nativeCallUi: { type: Number, enum: [1, 2] },
  privateChatPreview: { type: Number, enum: [1] },
  refreshedAt: { type: Date, required: true },
  expiresAt: { type: Date, required: true },
}, { versionKey: false });
schema.index({ user: 1, refreshedAt: -1 });
schema.index({ expiresAt: 1 }, { expireAfterSeconds: 0 });
export const FcmDevice = model<Device>('FcmDevice', schema);

const deviceId = (token: string) => createHash('sha256').update(token).digest('hex');
const DEVICE_TTL_MS = 60 * 24 * 3600 * 1000;

export async function claimFcmDevice(
  user: Types.ObjectId, token: string, platform: Device['platform'],
  nativeCallUi?: 1 | 2, privateChatPreview?: 1,
) {
  const filter = { _id: deviceId(token) };
  const refreshedAt = new Date();
  const callEnrollment = platform === 'android' && nativeCallUi === 2;
  const previewEnrollment = platform === 'android' && privateChatPreview === 1;
  const unset = {
    ...(!callEnrollment ? {nativeCallUi: 1} : {}),
    ...(!previewEnrollment ? {privateChatPreview: 1} : {}),
  };
  const changes = {
    $set: {
      user, token, platform, refreshedAt, expiresAt: new Date(refreshedAt.getTime() + DEVICE_TTL_MS),
      ...(callEnrollment ? {nativeCallUi} : {}),
      ...(previewEnrollment ? {privateChatPreview} : {}),
    },
    ...(Object.keys(unset).length ? {$unset: unset} : {}),
  };
  // The token hash is unique across accounts. A claim atomically moves ownership.
  try {
    await FcmDevice.updateOne(filter, changes, { upsert: true });
  } catch (error) {
    if ((error as { code?: number })?.code !== 11000) throw error;
    await FcmDevice.updateOne(filter, changes);
  }
}

export async function removeFcmDevice(user: Types.ObjectId, token: string) {
  // A delayed logout from the old owner cannot remove the new owner's registration.
  await FcmDevice.deleteOne({ _id: deviceId(token), user });
}

export function getFcmDevices(user: string, now = new Date()) {
  return FcmDevice.find({ user, expiresAt: { $gt: now } }).select('+token').sort({ refreshedAt: -1 }).limit(5).lean();
}

export async function hasFcmDevice(user: string) {
  return Boolean(await FcmDevice.exists({ user, expiresAt: { $gt: new Date() } }));
}
