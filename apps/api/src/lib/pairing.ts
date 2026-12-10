import { eligibleProfilePhotoFilter } from './profile-face-policy';
import type { Types } from 'mongoose';
import type { PairDTO } from '@f2s/shared';
import { ageFromDob } from '@f2s/shared';
import { destroyFolder } from '../config/cloudinary';
import { Message } from '../models/Content';
import { Pair, PairRequest, type IPair } from '../models/Pair';
import { User } from '../models/User';
import { Block } from '../models/Social';
import { GrowthRound } from '../models/Growth';
import { emitToUser, joinPairRoom, leavePairRoom, runPairEndedHooks } from '../realtime/bus';
import { conflict, notFound } from './errors';
import { recordGrowthPair } from './growth';
import { clearPreviewChat } from './chat-delivery';
import { postSystemMessage } from './messages';
import { notify } from './notify';
import { isOnlineNow, photoDTO } from './serialize';

type PairLike = Pick<IPair, 'members' | 'stats' | 'createdAt'> & { _id: Types.ObjectId };

export async function serializePair(pair: PairLike, viewerId: string): Promise<PairDTO> {
  const partnerId = pair.members.find((m) => String(m) !== viewerId) ?? pair.members[0];
  const partner = await User.findById(partnerId)
    .select('name dob photos verification mood interests isOnline lastActiveAt')
    .lean();
  const wins = (pair.stats?.wins ?? {}) as Record<string, number>;
  const streak = pair.stats?.streak;
  const holder = streak?.userId ? (String(streak.userId) === viewerId ? 'me' : 'partner') : null;

  return {
    id: String(pair._id),
    createdAt: new Date(pair.createdAt).toISOString(),
    partner: {
      id: String(partnerId),
      name: partner?.name ?? 'Your pair',
      age: partner?.dob ? ageFromDob(partner.dob) : null,
      photo: partner?.photos?.[0] ? photoDTO(partner.photos[0]) : null,
      online: partner ? isOnlineNow(partner) : false,
      verified: partner?.verification?.status === 'verified',
      mood: partner?.mood ?? null,
      interests: partner?.interests ?? [],
    },
    stats: {
      games: pair.stats?.games ?? 0,
      myWins: wins[viewerId] ?? 0,
      partnerWins: wins[String(partnerId)] ?? 0,
      streak: { holder: streak?.count ? holder : null, count: streak?.count ?? 0 },
    },
  };
}

/** Creates the pair, claiming both users atomically; rolls back if either was taken in the meantime. */
export async function createPair(aId: Types.ObjectId | string, bId: Types.ObjectId | string, growthRequest?: Types.ObjectId) {
  const pair = await Pair.create({ members: [aId, bId] });

  const claimA = await User.updateOne({ _id: aId, pairId: null, ...eligibleProfilePhotoFilter() }, { $set: { pairId: pair._id } });
  if (claimA.modifiedCount !== 1) {
    await Pair.deleteOne({ _id: pair._id });
    throw conflict('One of you is already paired', 'ALREADY_PAIRED');
  }
  const claimB = await User.updateOne({ _id: bId, pairId: null, ...eligibleProfilePhotoFilter() }, { $set: { pairId: pair._id } });
  if (claimB.modifiedCount !== 1) {
    await User.updateOne({ _id: aId, pairId: pair._id }, { $set: { pairId: null } });
    await Pair.deleteOne({ _id: pair._id });
    throw conflict('One of you is already paired', 'ALREADY_PAIRED');
  }

  if (growthRequest) {
    const [eligible, blocked] = await Promise.all([
      User.countDocuments({ _id: { $in: [aId, bId] }, onboarded: true, discoverable: true, emailVerified: true }),
      Block.exists({ $or: [{ blocker: aId, blocked: bId }, { blocker: bId, blocked: aId }] }),
    ]);
    if (eligible !== 2 || blocked) {
      await User.updateMany({ _id: { $in: [aId, bId] }, pairId: pair._id }, { $set: { pairId: null } });
      await Pair.deleteOne({ _id: pair._id });
      throw notFound('That request is no longer available', 'REQUEST_GONE');
    }
  }
  await PairRequest.updateMany(
    { status: 'pending', $or: [{ from: { $in: [aId, bId] } }, { to: { $in: [aId, bId] } }] },
    { $set: { status: 'cancelled', respondedAt: new Date() } },
  );

  for (const id of [String(aId), String(bId)]) {
    joinPairRoom(id, String(pair._id));
    emitToUser(id, 'pair:started', await serializePair(pair.toObject(), id));
  }
  await postSystemMessage(pair._id, "You're paired! Say hi, then pick a game or open the shared browser. 👋");
  await recordGrowthPair(pair._id, pair.createdAt, growthRequest);
  return pair;
}

/** Accepts a pending request addressed to `acceptorId` and creates the pair. */
export async function acceptRequest(requestId: string, acceptorId: string) {
  const eligiblePhoto = eligibleProfilePhotoFilter();
  if (Object.keys(eligiblePhoto).length) {
    const pending = await PairRequest.findOne({ _id: requestId, to: acceptorId, status: 'pending' }).select('from').lean();
    if (!pending || !await User.exists({ _id: pending.from, ...eligiblePhoto })) {
      throw notFound('That request is no longer available', 'REQUEST_GONE');
    }
  }
  const req = await PairRequest.findOneAndUpdate(
    { _id: requestId, to: acceptorId, status: 'pending',
      $or: [{ growthInvite: { $ne: true } }, { expiresAt: { $gt: new Date() } }] },
    { $set: { status: 'accepted', respondedAt: new Date() } },
    { new: true },
  );
  if (!req) throw notFound('That request is no longer available', 'REQUEST_GONE');

  try {
    const pair = await createPair(req.from, req.to, req.growthInvite ? req._id : undefined);
    await notify(req.from, 'pair_accepted', {
      actorId: acceptorId,
      data: { pairId: String(pair._id) },
      push: {
        title: "It's a pair!",
        body: 'Your pair request was accepted. Open Pairzee to say hello.',
        url: '/pair',
        tag: 'pair',
        channelId: 'pair_requests',
        data: { type: 'pair_accepted', pairId: String(pair._id), actorId: acceptorId },
      },
    });
    return pair;
  } catch (err) {
    await PairRequest.updateOne({ _id: req._id }, { $set: { status: 'cancelled' } });
    throw err;
  }
}

/** Ends a pair, wipes the chat and media, and tells both people. Idempotent. */
export async function endPair(pairId: Types.ObjectId | string, byUserId: string | null) {
  const pair = await Pair.findOneAndUpdate(
    { _id: pairId, status: 'active' },
    { $set: { status: 'ended', endedAt: new Date(), endedBy: byUserId } },
    { new: true },
  );
  if (!pair) return null;

  await User.updateMany({ _id: { $in: pair.members }, pairId: pair._id }, { $set: { pairId: null } });
  await Message.deleteMany({ pair: pair._id });
  await GrowthRound.deleteMany({ pair: pair._id });
  await clearPreviewChat(String(pair._id));
  void destroyFolder(`f2s/chat/${pair._id}`);
  runPairEndedHooks(String(pair._id));

  for (const m of pair.members) {
    const id = String(m);
    emitToUser(id, 'pair:ended', { by: byUserId });
    leavePairRoom(id, String(pair._id));
    if (byUserId && id !== byUserId) {
      await notify(id, 'unpaired', {
        actorId: byUserId,
        data: { pairId: String(pair._id) },
        push: {
          title: 'Pair ended',
          body: 'Your pair ended the shared space.',
          url: '/discover',
          tag: 'unpaired',
          channelId: 'general',
          data: { type: 'unpaired' },
        },
      });
    }
  }
  return pair;
}
