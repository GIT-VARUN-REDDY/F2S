import { discoverLivePhotoFilter } from './live-selfie-policy';
import type { FilterQuery, Types } from 'mongoose';
import { dobBoundsForAges, type Gender, type ProfileDTO, type ReactionKind } from '@f2s/shared';
import { PairRequest } from '../models/Pair';
import { eligibleProfilePhotoFilter } from './profile-face-policy';
import { Block, Swipe } from '../models/Social';
import type { IUser, UserDoc } from '../models/User';
import { ONLINE_WINDOW_MS, coordsOf, toProfile, type UserLike, type ViewerCtx } from './serialize';

/** Fields a card needs — keeps discover queries small and index-friendly. */
export const PROFILE_FIELDS = 'name dob gender bio city interests photos mood location lastActiveAt isOnline verification';

/** Check only the two relevant directed edges; do not load a person's entire block list. */
export async function isBlockedBetween(left: Types.ObjectId, right: Types.ObjectId | string) {
  return Boolean(await Block.exists({ $or: [
    { blocker: left, blocked: right },
    { blocker: right, blocked: left },
  ] }));
}

export interface EligibilityFilters {
  gender?: Gender[];
  interests?: string[];
  ageMin?: number;
  ageMax?: number;
  distance?: number;
  online?: boolean;
  verified?: boolean;
}

export const viewerCtx = (u: Pick<IUser, 'interests' | 'dob' | 'location'>): ViewerCtx => ({
  interests: u.interests ?? [],
  dob: u.dob ?? null,
  coords: coordsOf(u),
});

/** Everyone the viewer has blocked or been blocked by. */
export async function blockedWith(userId: Types.ObjectId): Promise<Types.ObjectId[]> {
  const rows = await Block.find({ $or: [{ blocker: userId }, { blocked: userId }] })
    .select('blocker blocked')
    .lean();
  return rows.map((b) => (String(b.blocker) === String(userId) ? b.blocked : b.blocker));
}

/**
 * Who may appear in `viewer`'s deck: every unpaired, discoverable, onboarded person except
 * those either side blocked. Skips are not a filter — past a skip, the person stays in the loop.
 */
export async function buildEligibleFilter(
  viewer: UserDoc,
  f: EligibilityFilters,
  alsoExclude: Types.ObjectId[] = [],
): Promise<{ filter: FilterQuery<IUser>; locationMissing: boolean }> {
  const excluded = [viewer._id, ...(await blockedWith(viewer._id)), ...alsoExclude];
  const filter: FilterQuery<IUser> = {
    _id: { $nin: excluded },
    onboarded: true,
    ...eligibleProfilePhotoFilter(),
    ...discoverLivePhotoFilter(),
    discoverable: true,
    pairId: null,
  };

  // Every unpaired person is in Find Pair. Gender narrows the deck only when the viewer
  // picks chips in the filter panel; the "I want to meet" lists are no longer a mutual
  // gate, because that hid people who simply had not ticked the viewer's gender.
  if (f.gender?.length) filter.gender = { $in: f.gender };

  if (f.ageMin !== undefined || f.ageMax !== undefined) {
    const { gte, lte } = dobBoundsForAges(f.ageMin ?? 18, f.ageMax ?? 80);
    filter.dob = { $gte: gte, $lte: lte };
  }
  if (f.interests?.length) filter.interests = { $in: f.interests };
  if (f.verified) filter['verification.status'] = 'verified';
  if (f.online) {
    filter.isOnline = true;
    filter.lastActiveAt = { $gt: new Date(Date.now() - ONLINE_WINDOW_MS) };
  }

  let locationMissing = false;
  if (f.distance) {
    const coords = coordsOf(viewer);
    if (coords) {
      // $geoWithin (unlike $near) composes with our own sort order and cursor pagination.
      filter.location = { $geoWithin: { $centerSphere: [coords, f.distance / 6378.1] } };
    } else {
      locationMissing = true;
    }
  }
  return { filter, locationMissing };
}

/** Adds relation (pending request) and reaction (wave/heart) context to a batch of profiles. */
export async function hydrateProfiles(viewer: UserDoc, rows: UserLike[]): Promise<ProfileDTO[]> {
  if (rows.length === 0) return [];
  const ids = rows.map((r) => r._id);
  const me = viewer._id;

  const [requests, reactions] = await Promise.all([
    PairRequest.find({
      status: 'pending',
      $or: [
        { from: me, to: { $in: ids } },
        { to: me, from: { $in: ids } },
      ],
    })
      .select('from to')
      .lean(),
    Swipe.find({ from: me, to: { $in: ids }, action: { $in: ['wave', 'heart'] } })
      .select('to action')
      .lean(),
  ]);

  const sent = new Set(requests.filter((r) => String(r.from) === String(me)).map((r) => String(r.to)));
  const received = new Set(requests.filter((r) => String(r.to) === String(me)).map((r) => String(r.from)));
  const reacted = new Map<string, ReactionKind>(reactions.map((s) => [String(s.to), s.action as ReactionKind]));
  const ctx = viewerCtx(viewer);

  return rows.map((u) => {
    const id = String(u._id);
    return toProfile(u, ctx, {
      relation: sent.has(id) ? 'sent' : received.has(id) ? 'received' : 'none',
      reaction: reacted.get(id) ?? null,
    });
  });
}
