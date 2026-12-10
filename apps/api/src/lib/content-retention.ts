import mongoose, { type Types } from 'mongoose';
import { logger } from '../config/logger';
import { Message, Notification } from '../models/Content';

export const CONTENT_RETENTION_SECONDS = 86_400;
export const CONTENT_RETENTION_MS = CONTENT_RETENTION_SECONDS * 1000;
const BATCH = 200;
const RUN_INTERVAL_MS = 30_000;
const QUERY_TIMEOUT_MS = 4_000;

interface RetainedDocument {
  _id: Types.ObjectId;
  createdAt: Date;
  retentionExpiresAt?: Date;
}

/**
 * Only delete dated content rows; never matches a missing, malformed or future
 * timestamp. Actual pair requests, games, and accounts are separate collections.
 * The active encrypted mailbox already uses a 24h expiry index and read cutoff.
 */
export function contentCutoff(now = Date.now()) {
  return new Date(now - CONTENT_RETENTION_MS);
}

/**
 * Limit both the deletion and migration write load. Older rows from before
 * rollout are erased in batches; recent existing rows get exact expiry dates
 * so MongoDB will purge them even when the API is not running. Newly written
 * notifications receive that date in notify.ts.
 */
export async function sweepContentRetention(now = Date.now(), batch = BATCH) {
  if (!Number.isInteger(batch) || batch < 1 || batch > BATCH) {
    throw new RangeError('Invalid content retention batch');
  }
  const db = mongoose.connection.db;
  if (!db || mongoose.connection.readyState !== 1) {
    throw new Error('Content retention requires the active database');
  }
  const cutoff = contentCutoff(now);
  // Query-operator $type also accepts arrays containing a date; this
  // expression requires the value itself to be a valid scalar BSON date.
  const scalarDate = { $expr: { $eq: [{ $type: '$createdAt' }, 'date'] } };
  const expired = { createdAt: { $lte: cutoff }, ...scalarDate };
  const unstamped = {
    createdAt: { $gt: cutoff },
    retentionExpiresAt: { $exists: false },
    ...scalarDate,
  };
  const result = { deletedNotifications: 0, deletedMessages: 0, stamped: 0 };
  // Restrict work to these two named models. Never traverse database collections.
  for (const [name, counter] of [
    [Notification.collection.name, 'deletedNotifications'],
    [Message.collection.name, 'deletedMessages'],
  ] as const) {
    const collection = db.collection<RetainedDocument>(name);
    const old = await collection.find(expired, {
      projection: { _id: 1 }, sort: { createdAt: 1 },
      limit: batch, maxTimeMS: QUERY_TIMEOUT_MS,
    }).toArray();
    if (old.length > 0) {
      const deleted = await collection.deleteMany(
        { ...expired, _id: { $in: old.map((row) => row._id) } },
        { maxTimeMS: QUERY_TIMEOUT_MS },
      );
      result[counter] += deleted.deletedCount;
    }

    const fresh = await collection.find(unstamped, {
      projection: { _id: 1, createdAt: 1 }, sort: { createdAt: 1 },
      limit: batch, maxTimeMS: QUERY_TIMEOUT_MS,
    }).toArray();
    if (fresh.length > 0) {
      const changed = await collection.bulkWrite(fresh.map((row) => ({
        updateOne: {
          // Do not overwrite an expiry assigned by a concurrent instance.
          filter: { _id: row._id, createdAt: row.createdAt, retentionExpiresAt: { $exists: false } },
          update: { $set: { retentionExpiresAt: new Date(row.createdAt.getTime() + CONTENT_RETENTION_MS) } },
        },
      })), { ordered: false });
      result.stamped += changed.modifiedCount;
    }
  }
  return result;
}

/** Non-overlapping, best-effort work; normal reads already honor the cutoff. */
export function scheduleContentRetention() {
  let stopped = false;
  let next: ReturnType<typeof setTimeout> | undefined;
  let current: Promise<void> | undefined;
  const tick = () => {
    current = sweepContentRetention()
      .then(({ deletedNotifications, deletedMessages, stamped }) => {
        if (deletedNotifications || deletedMessages || stamped) {
          logger.info({ deletedNotifications, deletedMessages, stamped }, 'Expired content retention sweep');
        }
      })
      .catch((err: unknown) => logger.warn({ err }, 'Content retention sweep will retry'))
      .finally(() => {
        if (!stopped) {
          next = setTimeout(tick, RUN_INTERVAL_MS);
          next.unref();
        }
      });
  };
  next = setTimeout(tick, 0);
  next.unref();
  return async () => {
    stopped = true;
    if (next) clearTimeout(next);
    await current;
  };
}
