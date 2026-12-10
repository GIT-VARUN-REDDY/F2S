import { env } from '../config/env';
import type { IPhoto } from '../models/User';

export const PROFILE_FACE_REVISION = 1;
export const PROFILE_PHOTO_REQUIRED_MESSAGE = 'Choose a recent photo of yourself with one clear face to use Pairzee.';

export function profilePhotoRequired(user: { photos?: IPhoto[] | null }): boolean {
  return env.PROFILE_FACE_GATE_ENABLED && user.photos?.[0]?.faceCheckRevision !== PROFILE_FACE_REVISION;
}

/** A verdict is attached to the primary asset, not to the owner or other photos. */
export function eligibleProfilePhotoFilter(): { 'photos.0.faceCheckRevision'?: number } {
  return env.PROFILE_FACE_GATE_ENABLED ? { 'photos.0.faceCheckRevision': PROFILE_FACE_REVISION } : {};
}

/** Cloudinary ids are minted in our upload route; only its owner folder is accepted. */
export function ownsProfilePhotoId(publicId: string, accountId: string): boolean {
  if (!/^[a-f0-9]{24}$/i.test(accountId)) return false;
  const prefix = `f2s/profiles/${accountId}/`;
  return publicId.startsWith(prefix) && /^[a-zA-Z0-9_-]{1,160}$/.test(publicId.slice(prefix.length));
}
