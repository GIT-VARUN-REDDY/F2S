import { env } from '../config/env';
import { liveSelfieAvailable, verifiedMainPhoto } from './live-selfie-policy';
import { profilePhotoRequired } from './profile-face-policy';
import type { Types } from 'mongoose';
import {
  ageFromDob,
  compatibilityScore,
  haversineKm,
  sharedInterests,
  type MeDTO,
  type NotificationDTO,
  type PhotoDTO,
  type ProfileDTO,
  type ReactionKind,
  type UserLite,
} from '@f2s/shared';
import { imageUrls } from '../config/cloudinary';
import type { IPhoto, IUser } from '../models/User';
import type { INotification } from '../models/Content';

/** A user as returned by `.lean()` or a hydrated doc — only the fields serializers touch. */
export type UserLike = Pick<IUser, 'name' | 'photos'> & Partial<IUser> & { _id: Types.ObjectId };

export const ONLINE_WINDOW_MS = 5 * 60_000;

export const photoDTO = (p: IPhoto): PhotoDTO => ({
  publicId: p.publicId,
  width: p.width,
  height: p.height,
  ...imageUrls(p.publicId),
});

export const REST_ACTIVE_WINDOW_MS = 30_000;

export const isOnlineNow = (u: Pick<IUser, 'isOnline' | 'lastActiveAt'>): boolean => {
  const age = Date.now() - new Date(u.lastActiveAt).getTime();
  return (Boolean(u.isOnline) && age < ONLINE_WINDOW_MS) || age < REST_ACTIVE_WINDOW_MS;
};

export const coordsOf = (u: Pick<IUser, 'location'>): [number, number] | null =>
  u.location?.coordinates?.length === 2 ? [u.location.coordinates[0], u.location.coordinates[1]] : null;

export const toLite = (u: UserLike): UserLite => ({
  id: String(u._id),
  name: u.name,
  photo: u.photos?.[0] ? photoDTO(u.photos[0]) : null,
  verified: u.verification?.status === 'verified',
});

export function toMe(u: UserLike & { passwordHash?: string | null }, extra?: { hasPassword?: boolean }): MeDTO {
  return {
    id: String(u._id),
    email: u.email ?? '',
    name: u.name,
    dob: u.dob ? new Date(u.dob).toISOString().slice(0, 10) : null,
    age: u.dob ? ageFromDob(u.dob) : null,
    gender: u.gender ?? null,
    lookingFor: u.lookingFor ?? [],
    interests: u.interests ?? [],
    bio: u.bio ?? '',
    city: u.city ?? '',
    hasLocation: Boolean(u.location),
    photos: (u.photos ?? []).map(photoDTO),
    mood: u.mood ?? null,
    onboarded: Boolean(u.onboarded),
    profilePhotoRequired: profilePhotoRequired(u),
    ...(liveSelfieAvailable(String(u._id)) ? { liveSelfieEnabled: true, photoVerified: verifiedMainPhoto(u) } : {}),
    discoverable: u.discoverable !== false,
    pairId: u.pairId ? String(u.pairId) : null,
    inviteCode: u.inviteCode ?? '',
    verification: { status: u.verification?.status ?? 'none' },
    settings: { dnd: Boolean(u.settings?.dnd) },
    role: u.role ?? 'user',
    hasPassword: extra?.hasPassword ?? Boolean(u.passwordHash),
    createdAt: new Date(u.createdAt ?? Date.now()).toISOString(),
  };
}

export interface ViewerCtx {
  interests: string[];
  dob: Date | null;
  coords: [number, number] | null;
}

export function toProfile(
  u: UserLike,
  viewer: ViewerCtx,
  extra: { relation?: ProfileDTO['relation']; reaction?: ReactionKind | null } = {},
): ProfileDTO {
  const theirs = coordsOf(u);
  let distanceKm: number | null = null;
  if (viewer.coords && theirs) distanceKm = Math.max(1, Math.ceil(haversineKm(viewer.coords, theirs)));

  return {
    id: String(u._id),
    name: u.name,
    age: u.dob ? ageFromDob(u.dob) : 0,
    gender: u.gender ?? 'other',
    bio: u.bio ?? '',
    city: u.city ?? '',
    interests: u.interests ?? [],
    photos: (u.photos ?? []).map(photoDTO),
    mood: u.mood ?? null,
    ...(env.DISCOVER_SELFIE_ENABLED ? { photoVerified: verifiedMainPhoto(u) } : {}),
    online: u.lastActiveAt ? isOnlineNow(u as IUser) : false,
    verified: u.verification?.status === 'verified',
    distanceKm,
    compat: compatibilityScore(
      { interests: viewer.interests, dob: viewer.dob ?? null, coords: viewer.coords },
      { interests: u.interests ?? [], dob: u.dob ?? null, coords: theirs },
    ),
    sharedInterests: sharedInterests(viewer.interests, u.interests ?? []),
    relation: extra.relation ?? 'none',
    reaction: extra.reaction ?? null,
  };
}

export function toNotification(n: INotification, actor: UserLike | null): NotificationDTO {
  return {
    id: String(n._id),
    type: n.type,
    actor: actor ? toLite(actor) : null,
    data: (n.data ?? {}) as NotificationDTO['data'],
    readAt: n.readAt ? new Date(n.readAt).toISOString() : null,
    createdAt: new Date(n.createdAt).toISOString(),
  };
}
