import { createHash, randomUUID } from 'node:crypto';
import mongoose, { Types } from 'mongoose';
import { logger } from '../config/logger';
import { Notification } from '../models/Content';
import { Pair } from '../models/Pair';
import { User } from '../models/User';
import { emitToUser } from '../realtime/bus';
import { isBlockedBetween } from './discover';
import { AppError, conflict } from './errors';
import { activeMatch, changeAvailability, type AvailabilityInput, type FreeTogetherScope, type FreeTogetherState, type Match } from './free-together';
import { eligibleProfilePhotoFilter } from './profile-face-policy';
import { sendPush } from './push';
import { toNotification } from './serialize';

export const FREE_TOGETHER_COLLECTION = 'free_together_windows';
const indexes = new WeakMap<mongoose.mongo.Db, Promise<string>>();
const LEASE_MS = 10_000;

const storageUnavailable = () => new AppError(
  503, 'FREE_TOGETHER_UNAVAILABLE', 'Free Together is temporarily unavailable. Try again soon.',
);
const pairEnded = () => conflict('This pair is no longer available.', 'PAIR_ENDED');

function collection() {
  const db = mongoose.connection.db;
  if (!db) throw storageUnavailable();
  return { db, windows: db.collection<FreeTogetherState>(FREE_TOGETHER_COLLECTION) };
}

async function requireTTLIndex() {
  const { db, windows } = collection();
  let pending = indexes.get(db);
  if (!pending) {
    pending = windows.createIndex({ expiresAt: 1 }, { expireAfterSeconds: 0 }).catch(() => {
      indexes.delete(db);
      throw storageUnavailable();
    });
    indexes.set(db, pending);
  }
  await pending;
  return windows;
}

export async function currentFreeTogetherScope(memberId: Types.ObjectId | string, pairId: Types.ObjectId | string | null | undefined): Promise<FreeTogetherScope> {
  if (!pairId) throw pairEnded();
  const pair = await Pair.findOne({ _id: pairId, status: 'active', members: memberId })
    .select('_id members').lean();
  const partnerId = pair?.members.find((id) => String(id) !== String(memberId));
  if (!pair || pair.members.length !== 2 || !partnerId) throw pairEnded();
  const [count, blocked] = await Promise.all([
    User.countDocuments({
      _id: { $in: pair.members }, pairId: pair._id, onboarded: true, ...eligibleProfilePhotoFilter(),
    }),
    isBlockedBetween(new Types.ObjectId(memberId), partnerId),
  ]);
  if (count !== 2 || blocked) throw pairEnded();
  return { pairId: String(pair._id), partnerId: String(partnerId), memberId: String(memberId) };
}

async function recheck(scope: FreeTogetherScope) {
  const current = await currentFreeTogetherScope(scope.memberId, scope.pairId);
  if (current.partnerId !== scope.partnerId) throw pairEnded();
}

export async function loadFreeTogether(scope: FreeTogetherScope) {
  const { windows } = collection();
  const state = await windows.findOne({ _id: scope.pairId }).catch(() => { throw storageUnavailable(); });
  await recheck(scope);
  return state;
}

/** Uses the primary _id index plus a random revision (never reused even after
 * TTL deletion) for concurrency between processes, users and retrying requests.
 */
export async function saveFreeTogether(scope: FreeTogetherScope, input: AvailabilityInput) {
  const windows = await requireTTLIndex();
  for (let i = 0; i < 12; i++) {
    const prior = await windows.findOne({ _id: scope.pairId }).catch(() => { throw storageUnavailable(); });
    await recheck(scope);
    const now = new Date();
    const next = changeAvailability(scope, prior, input, now);
    if (!next) return prior;
    let changed = false;
    try {
      if (!prior) {
        await windows.insertOne(next);
        changed = true;
      } else {
        const result = await windows.replaceOne({ _id: scope.pairId, revision: prior.revision }, next);
        changed = result.modifiedCount === 1;
      }
    } catch (err) {
      if ((err as { code?: number } | null)?.code !== 11000) throw storageUnavailable();
    }
    if (!changed) continue;
    try {
      await recheck(scope);
    } catch (err) {
      if (err instanceof AppError && err.code === 'PAIR_ENDED') {
        await windows.deleteOne({ _id: scope.pairId, revision: next.revision }).catch(() => undefined);
      }
      throw err;
    }

    const beforeMatch = activeMatch(prior, now);
    const afterMatch = activeMatch(next, now);
    const hint = { pairId: scope.pairId };
    emitToUser(scope.memberId, 'free_together:update', hint);
    // Unmatched declarations are private, including the realtime event itself.
    if (beforeMatch || afterMatch) emitToUser(scope.partnerId, 'free_together:update', hint);

    // Expired records also have TTL; this removes old/cancelled alerts now.
    if (prior?.match && prior.match.id !== afterMatch?.id) {
      await Notification.deleteMany({ type: 'free_together', 'data.pairId': scope.pairId, 'data.matchId': prior.match.id })
        .catch(() => logger.warn('Could not immediately remove expired Free Together notices'));
    } else if (afterMatch && beforeMatch && afterMatch.until < beforeMatch.until) {
      await Notification.updateMany({
        type: 'free_together', 'data.pairId': scope.pairId, 'data.matchId': afterMatch.id,
        retentionExpiresAt: { $gt: afterMatch.until },
      }, { $set: { retentionExpiresAt: afterMatch.until, 'data.expiresAt': afterMatch.until.toISOString() } })
        .catch(() => logger.warn('Could not immediately shorten Free Together notices'));
    }
    return next;
  }
  throw storageUnavailable();
}

async function stillCurrent(scope: FreeTogetherScope, matchId: string) {
  try {
    await recheck(scope);
    const { windows } = collection();
    const row = await windows.findOne({
      _id: scope.pairId, 'match.id': matchId, 'match.until': { $gt: new Date() },
    });
    return activeMatch(row, new Date());
  } catch {
    return null;
  }
}

function notificationId(pairId: string, matchId: string, recipientId: string) {
  // Deterministic recipient/match ID uses the existing notification _id unique
  // index. No destructive migration or extra permanent delivery table.
  return new Types.ObjectId(createHash('sha256').update(`free-together:${pairId}:${matchId}:${recipientId}`).digest('hex').slice(0, 24));
}

async function deliverOne(scope: FreeTogetherScope, match: Match, recipientId: string) {
  const { windows } = collection();
  const key = `match.deliveries.${recipientId}`;
  const now = new Date();
  const token = randomUUID();
  const claim = await windows.updateOne({
    _id: scope.pairId, 'match.id': match.id, 'match.until': { $gt: now },
    [`${key}.sent`]: { $ne: true },
    $or: [{ [key]: { $exists: false } }, { [`${key}.leaseUntil`]: { $lte: now } }],
  }, {
    $set: { [key]: { token, leaseUntil: new Date(now.getTime() + LEASE_MS), sent: false }, revision: randomUUID() },
  });
  if (claim.modifiedCount !== 1) return;
  const _id = notificationId(scope.pairId, match.id, recipientId);
  const claimFilter = { _id: scope.pairId, 'match.id': match.id, [`${key}.token`]: token };
  try {
    const valid = await stillCurrent(scope, match.id);
    if (!valid) return;
    // Persistent inbox row first. If a process goes away before completing
    // delivery, another read can recover the lease; upsert prevents duplicates.
    const data = { pairId: scope.pairId, matchId: match.id, expiresAt: valid.until.toISOString() };
    const result = await Notification.updateOne({ _id }, {
      $setOnInsert: { _id, user: recipientId, type: 'free_together', actor: null, data,
        createdAt: now, readAt: null, retentionExpiresAt: valid.until },
    }, { upsert: true, runValidators: true, timestamps: false });
    // Mark delivered before attempting transient transports. Clearing an inbox
    // does not cause its invitation to be recreated on a later status refresh.
    const acknowledged = await windows.updateOne(claimFilter, {
      $set: { [`${key}.sent`]: true, revision: randomUUID() },
    });
    const current = await stillCurrent(scope, match.id);
    if (!current) {
      await Notification.deleteOne({ _id });
      return;
    }
    if (current.until < valid.until) {
      data.expiresAt = current.until.toISOString();
      await Notification.updateOne({ _id, retentionExpiresAt: { $gt: current.until } },
        { $set: { retentionExpiresAt: current.until, 'data.expiresAt': data.expiresAt } });
    }
    if (!result.upsertedCount || !acknowledged.modifiedCount) return;

    emitToUser(recipientId, 'notification:new', toNotification({
      _id, user: new Types.ObjectId(recipientId), type: 'free_together', actor: null, data,
      createdAt: now, readAt: null,
    }, null));
    if (current.pushAllowed) {
      const expiry = Math.min(current.until.getTime(), valid.until.getTime());
      void sendPush(recipientId, {
        title: 'Pairzee invitation', body: 'Open Pairzee to see your invitation.',
        channelId: 'general', url: '/pair', eventId: String(_id), tag: String(_id),
        expiresAt: expiry, data: { type: 'free_together', pairId: scope.pairId, matchId: match.id },
      }, () => Date.now() < expiry, {
        webOnlyIfOffline: true,
        stillRelevant: async () => {
          const live = await stillCurrent(scope, match.id);
          return !!live && live.until.getTime() >= expiry;
        },
      }).catch(() => logger.warn('Free Together push failed'));
    }
  } catch {
    // Preserve a retryable lease on storage failure; never log private fields.
    logger.warn('Free Together invitation persistence will retry on next read');
  }
}

export async function reconcileFreeTogetherInvitations(scope: FreeTogetherScope, state: FreeTogetherState | null) {
  const match = activeMatch(state, new Date());
  if (!match) return false;
  // Both participants must explicitly opt in. Delivery is claimed independently
  // so a failure for one cannot block the other, across all API processes.
  const pending = [scope.memberId, scope.partnerId].filter((id) => !match.deliveries[id]?.sent);
  await Promise.allSettled(pending.map((id) => deliverOne(scope, match, id)));
  return pending.length > 0;
}

/** Used only for the signed-in account's inbox. A stale, cancelled or blocked
 * match cannot be queried or displayed, even before the TTL monitor sweeps.
 */
export async function visibleFreeTogetherMatch(memberId: Types.ObjectId, pairId: Types.ObjectId | null | undefined) {
  if (!pairId) return null;
  try {
    const { windows } = collection();
    const state = await windows.findOne({ _id: String(pairId), 'match.until': { $gt: new Date() } });
    const match = activeMatch(state, new Date());
    if (!match) return null;
    const scope = await currentFreeTogetherScope(memberId, pairId);
    const current = await stillCurrent(scope, match.id);
    return current ? { pairId: String(pairId), matchId: current.id } : null;
  } catch {
    return null; // Other notification categories remain usable.
  }
}
