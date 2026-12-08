import { Types } from 'mongoose';
import { z } from 'zod';
import { idSchema } from '@f2s/shared';
import { badRequest, conflict, notFound } from './errors';
import { notify } from './notify';
import { Pair, type IHangout, type IPair } from '../models/Pair';

const maxAhead = 30 * 86400_000;
export const hangoutParams = z.object({ pairId: idSchema });
export const hangoutProposal = z.object({
  activity: z.enum(['call', 'watch', 'play']),
  startsAt: z.string().datetime(),
  expectedId: idSchema.nullable(),
}).strict();
export const hangoutAcceptance = z.object({ id: idSchema }).strict();

function pairScope(pairId: string, memberId: string) {
  return { _id: pairId, status: 'active' as const, members: memberId };
}

function toDTO(value: IHangout | null | undefined, now: Date) {
  if (!value || value.startsAt <= now) return null;
  return {
    id: String(value.revision),
    activity: value.activity,
    startsAt: value.startsAt.toISOString(),
    proposedBy: String(value.proposedBy),
    status: value.status,
  };
}

export async function getHangout(pairId: string, memberId: string, now = new Date()) {
  const pair = await Pair.findOne(pairScope(pairId, memberId)).select('hangout').lean();
  if (!pair) throw notFound('This Pair Space is no longer available.');
  return toDTO(pair.hangout, now);
}

async function inform(pair: Pick<IPair, '_id' | 'members'>, actorId: string, event: 'proposed' | 'accepted') {
  const other = pair.members.find((id) => String(id) !== actorId);
  if (!other) return;
  await notify(other, 'system', {
    actorId,
    data: {
      event: 'pair_hangout',
      pairId: String(pair._id),
      message: event === 'accepted'
        ? 'Your pair accepted your hangout'
        : 'Your pair suggested a hangout',
    },
  });
}

export async function proposeHangout(
  pairId: string,
  memberId: string,
  input: z.infer<typeof hangoutProposal>,
  now = new Date(),
) {
  const startsAt = new Date(input.startsAt);
  const distance = startsAt.getTime() - now.getTime();
  if (!Number.isFinite(distance) || distance <= 0 || distance > maxAhead) {
    throw badRequest('Choose a future time within the next 30 days.', 'HANGOUT_TIME');
  }

  const hangout: IHangout = {
    revision: new Types.ObjectId(),
    proposedBy: new Types.ObjectId(memberId),
    activity: input.activity,
    startsAt,
    status: 'pending',
  };
  const guard = input.expectedId === null
    ? { $or: [{ hangout: { $exists: false } }, { hangout: null }, { 'hangout.startsAt': { $lte: now } }] }
    : { 'hangout.revision': new Types.ObjectId(input.expectedId), 'hangout.startsAt': { $gt: now } };
  const updated = await Pair.findOneAndUpdate(
    { ...pairScope(pairId, memberId), ...guard },
    { $set: { hangout } },
    { new: true, runValidators: true },
  ).select('hangout members').lean();
  if (!updated) throw conflict('This hangout has changed. Refresh and try again.', 'HANGOUT_CHANGED');
  await inform(updated, memberId, 'proposed');
  return toDTO(updated.hangout, now);
}

export async function acceptHangout(pairId: string, memberId: string, id: string, now = new Date()) {
  const updated = await Pair.findOneAndUpdate(
    {
      ...pairScope(pairId, memberId),
      'hangout.revision': new Types.ObjectId(id),
      'hangout.status': 'pending',
      'hangout.startsAt': { $gt: now },
      'hangout.proposedBy': { $ne: new Types.ObjectId(memberId) },
    },
    { $set: { 'hangout.status': 'accepted', 'hangout.revision': new Types.ObjectId() } },
    { new: true, runValidators: true },
  ).select('hangout members').lean();
  if (!updated) throw conflict('This hangout can no longer be accepted. Refresh to see the current plan.', 'HANGOUT_CHANGED');
  await inform(updated, memberId, 'accepted');
  return toDTO(updated.hangout, now);
}
