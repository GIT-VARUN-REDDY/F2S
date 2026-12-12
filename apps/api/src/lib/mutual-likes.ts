import { discoverLivePhotoFilter } from './live-selfie-policy';
import type { FilterQuery, Types } from 'mongoose';
import { PairRequest } from '../models/Pair';
import { Block, Swipe } from '../models/Social';
import { User, type IUser } from '../models/User';
import { eligibleProfilePhotoFilter } from './profile-face-policy';

const SCAN_LIMIT = 200;
const SUGGESTION_LIMIT = 3;
const eligible = (): FilterQuery<IUser> => ({
  onboarded: true,
  discoverable: true,
  pairId: null,
  ...eligibleProfilePhotoFilter(),
    ...discoverLivePhotoFilter(),
});

async function blockedAmong(me: Types.ObjectId, ids: Types.ObjectId[]) {
  const blocks = await Block.find({ $or: [
    { blocker: me, blocked: { $in: ids } },
    { blocked: me, blocker: { $in: ids } },
  ] }).select('blocker blocked').lean();
  return new Set(blocks.map((block) =>
    String(block.blocker) === String(me) ? String(block.blocked) : String(block.blocker)));
}

/** No stored event, notification, or exposure of a one-directional heart. */
export async function mutualLikeSuggestions(me: Types.ObjectId) {
  if (!await User.exists({ _id: me, ...eligible() })) return [];
  const outgoing = await Swipe.find({ from: me, action: 'heart' })
    .sort({ createdAt: -1, _id: -1 }).limit(SCAN_LIMIT).select('to').lean();
  if (!outgoing.length) return [];
  const reverse = await Swipe.find({ from: { $in: outgoing.map((like) => like.to) }, to: me, action: 'heart' })
    .select('from').lean();
  const reciprocated = new Set(reverse.map((like) => String(like.from)));
  const ordered = outgoing.map((like) => like.to).filter((id) => reciprocated.has(String(id)));
  if (!ordered.length) return [];

  const [profiles, blocked, requested, resolvedIncoming] = await Promise.all([
    User.find({ _id: { $in: ordered }, ...eligible() }).select('name').lean(),
    blockedAmong(me, ordered),
    PairRequest.distinct('to', { from: me, to: { $in: ordered } }),
    PairRequest.distinct('from', { to: me, from: { $in: ordered }, status: { $ne: 'pending' } }),
  ]);
  const byId = new Map(profiles.map((profile) => [String(profile._id), profile.name]));
  for (const id of [...requested, ...resolvedIncoming]) blocked.add(String(id));
  return ordered.flatMap((id) => {
    const name = byId.get(String(id));
    return name && !blocked.has(String(id)) ? [{ id: String(id), name }] : [];
  }).slice(0, SUGGESTION_LIMIT);
}

/** Re-check a tapped suggestion; then the usual pair-request consent still applies. */
export async function canRequestMutualLike(me: Types.ObjectId, other: Types.ObjectId) {
  if (String(me) === String(other)) return false;
  const hearts = await Swipe.countDocuments({
    action: 'heart', $or: [{ from: me, to: other }, { from: other, to: me }],
  });
  if (hearts !== 2) return false; // Cheap indexed path for ordinary one-sided likes.
  const [people, blocked, priorRequest] = await Promise.all([
    User.countDocuments({ _id: { $in: [me, other] }, ...eligible() }),
    blockedAmong(me, [other]),
    PairRequest.exists({ $or: [
      { from: me, to: other },
      { to: me, from: other, status: { $ne: 'pending' } },
    ] }),
  ]);
  return people === 2 && !blocked.has(String(other)) && !priorRequest;
}
