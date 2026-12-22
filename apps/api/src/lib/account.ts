import { destroyFolder } from '../config/cloudinary';
import { FcmDevice } from '../models/FcmDevice';
import { GrowthInvite } from '../models/Growth';
import { Notification } from '../models/Content';
import { PairRequest } from '../models/Pair';
import { Block, RefreshToken, Report, Swipe } from '../models/Social';
import { User, type UserDoc } from '../models/User';
import { endPair } from './pairing';

/** Hard-deletes a person and everything attached to them. */
export async function deleteAccount(user: Pick<UserDoc, '_id' | 'pairId'>) {
  const id = user._id;
  if (user.pairId) await endPair(user.pairId, String(id));

  await Promise.all([
    PairRequest.deleteMany({ $or: [{ from: id }, { to: id }] }),
    Swipe.deleteMany({ $or: [{ from: id }, { to: id }] }),
    Block.deleteMany({ $or: [{ blocker: id }, { blocked: id }] }),
    Report.deleteMany({ reporter: id }),
    Notification.deleteMany({ $or: [{ user: id }, { actor: id }] }),
    RefreshToken.deleteMany({ user: id }),
    FcmDevice.deleteMany({ user: id }),
    GrowthInvite.deleteMany({ owner: id }),
    destroyFolder(`f2s/profiles/${id}`),
    destroyFolder(`f2s/selfies/${id}`),
  ]);
  await User.deleteOne({ _id: id });
}
