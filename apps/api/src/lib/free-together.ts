import { randomUUID } from 'node:crypto';
import { z } from 'zod';
import { AppError, conflict } from './errors';

export const availabilitySchema = z.object({
  pairId: z.string().regex(/^[a-f0-9]{24}$/),
  minutes: z.union([z.literal(5), z.literal(15), z.literal(30), z.null()]),
  requestId: z.string().uuid(),
}).strict();
export type AvailabilityInput = z.infer<typeof availabilitySchema>;
export type FreeTogetherScope = { pairId: string; memberId: string; partnerId: string };

type Receipt = { id: string; at: Date };
type MemberWindow = { until: Date | null; receipts: Receipt[] };
export type Delivery = { token: string; leaseUntil: Date; sent: boolean };
export type Match = {
  id: string;
  until: Date;
  pushAllowed: boolean;
  deliveries: Record<string, Delivery>;
};
export interface FreeTogetherState {
  _id: string;
  revision: string;
  members: Record<string, MemberWindow>;
  match: Match | null;
  lastPushAt: Date | null;
  expiresAt: Date;
}

const MINUTE = 60_000;
const RECEIPT_LIFETIME = 60 * MINUTE;
const MAX_RECEIPTS = 256;
const PUSH_COOLDOWN = MINUTE;

export function activeUntil(value: Date | null | undefined, now: Date): Date | null {
  return value && value.getTime() > now.getTime() ? value : null;
}

export function activeMatch(state: FreeTogetherState | null, now: Date): Match | null {
  if (!state || !state.match || !activeUntil(state.match.until, now)) return null;
  return state.match;
}

export function freeTogetherResponse(scope: FreeTogetherScope, state: FreeTogetherState | null, now: Date) {
  const myUntil = activeUntil(state?.members[scope.memberId]?.until, now);
  const match = myUntil && activeMatch(state, now);
  // No partner-specific time, status, or identifier is returned unless both
  // deliberately declared overlapping availability.
  return {
    pairId: scope.pairId,
    serverNow: now.toISOString(),
    myUntil: myUntil?.toISOString() ?? null,
    overlapUntil: match?.until.toISOString() ?? null,
    matchId: match?.id ?? null,
  };
}

export function assertAvailabilityPair(scope: FreeTogetherScope, input: AvailabilityInput) {
  if (scope.pairId !== input.pairId) {
    throw conflict('Your pair changed. Open Free Together again.', 'FREE_TOGETHER_PAIR_CHANGED');
  }
}

/** Pure state transition. A compare-and-swap on revision commits this whole
 * result, so a concurrent submission cannot erase the other member's window.
 * Request receipts survive newer mutations and expiration of availability.
 */
export function changeAvailability(
  scope: FreeTogetherScope, prior: FreeTogetherState | null, input: AvailabilityInput, now: Date,
): FreeTogetherState | null {
  assertAvailabilityPair(scope, input);
  const millis = now.getTime();
  const own = prior?.members[scope.memberId];
  const receipts = (own?.receipts ?? []).filter((r) => r.at.getTime() > millis - RECEIPT_LIFETIME);
  if (receipts.some((r) => r.id === input.requestId)) return null;
  // Bound request history without discarding any recent receipt. Reserve the
  // final slot for withdrawing availability, never lock an active user in.
  if (receipts.length >= MAX_RECEIPTS - 1 && input.minutes !== null) {
    throw new AppError(429, 'RATE_LIMITED', 'Too many availability changes. Take a break.');
  }
  if (receipts.length >= MAX_RECEIPTS) {
    throw new AppError(429, 'RATE_LIMITED', 'Too many availability changes. Take a break.');
  }

  const members: Record<string, MemberWindow> = {};
  const partner = prior?.members[scope.partnerId];
  if (partner) {
    const partnerReceipts = partner.receipts.filter((r) => r.at.getTime() > millis - RECEIPT_LIFETIME);
    const partnerUntil = activeUntil(partner.until, now);
    if (partnerReceipts.length || partnerUntil) {
      members[scope.partnerId] = { until: partnerUntil, receipts: partnerReceipts };
    }
  }
  members[scope.memberId] = {
    until: input.minutes === null ? null : new Date(millis + input.minutes * MINUTE),
    receipts: [...receipts, { id: input.requestId, at: now }],
  };
  const theirs = activeUntil(members[scope.partnerId]?.until, now);
  const mine = members[scope.memberId]!.until;
  const oldMatch = activeMatch(prior, now);
  let match: Match | null = null;
  let lastPushAt = prior?.lastPushAt ?? null;
  if (mine && theirs) {
    const until = new Date(Math.min(mine.getTime(), theirs.getTime()));
    if (oldMatch) {
      // Editing a window in an uninterrupted overlap never sends a new invite.
      match = { ...oldMatch, until };
    } else {
      const pushAllowed = !lastPushAt || millis - lastPushAt.getTime() >= PUSH_COOLDOWN;
      match = { id: randomUUID(), until, pushAllowed, deliveries: {} };
      if (pushAllowed) lastPushAt = now;
    }
  }
  return {
    _id: scope.pairId,
    revision: randomUUID(),
    members,
    match,
    lastPushAt,
    // All persisted windows and idempotency receipts are short-lived. Mongo's
    // TTL monitor handles physical removal even when this API is sleeping.
    expiresAt: new Date(millis + RECEIPT_LIFETIME),
  };
}
