import { env } from '../config/env';
import type { IPhoto } from '../models/User';

export const LIVE_SELFIE_REVISION = 1;

export function verifiedMainPhoto(user: { photos?: IPhoto[] | null }) {
  return user.photos?.[0]?.selfieMatchRevision === LIVE_SELFIE_REVISION;
}

const pilotAccounts = new Set(env.DISCOVER_SELFIE_PILOT_ACCOUNTS.toLowerCase().split(',').filter(Boolean));
export function liveSelfieAvailable(accountId: string) {
  return env.DISCOVER_SELFIE_ENABLED && (!pilotAccounts.size || pilotAccounts.has(accountId));
}

/** Only discovery callers use this filter. Pair, chat and call access don't. */
export function discoverLivePhotoFilter() {
  return env.DISCOVER_SELFIE_ENFORCED ? { 'photos.0.selfieMatchRevision': LIVE_SELFIE_REVISION } : {};
}

export function keepVerificationOnlyOnSamePrimary(next: IPhoto[], previous?: IPhoto) {
  return next.map((photo, i) => {
    const rest = { publicId: photo.publicId, width: photo.width, height: photo.height, faceCheckRevision: photo.faceCheckRevision };
    return i === 0 && photo.publicId === previous?.publicId && previous.selfieMatchRevision === LIVE_SELFIE_REVISION
      ? { ...rest, selfieMatchRevision: LIVE_SELFIE_REVISION } : rest;
  });
}
