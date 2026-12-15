import { createHash } from 'node:crypto';
import express, { Router } from 'express';
import rateLimit from 'express-rate-limit';
import { env } from '../config/env';
import { asyncHandler, AppError, badRequest, conflict, forbidden, notFound } from '../lib/errors';
import { createChallengeStore, maxSelfieJpeg, splitCaptures } from '../lib/live-selfie-challenges';
import { selfieCaptureError } from '../lib/live-selfie-feedback';
import { LIVE_SELFIE_REVISION, liveSelfieAvailable } from '../lib/live-selfie-policy';
import { createSelfieReferenceStore } from '../lib/live-selfie-reference-store';
import { compareLiveSelfie, loadSelfieModels, prepareSelfieReference, type CaptureIssue } from '../lib/live-selfie-models';
import { PROFILE_FACE_REVISION, ownsProfilePhotoId } from '../lib/profile-face-policy';
import { readProfileJpeg } from '../lib/profile-face';
import { toMe } from '../lib/serialize';
import { verifyImageUpload } from '../lib/uploads';
import { requireAuth } from '../middleware/auth';
import { User, type SelfieJob, type IUser } from '../models/User';

export const liveSelfieRouter = Router();
const challenges = createChallengeStore();
const references = createSelfieReferenceStore();
let active = false;
const limit = (max: number) => rateLimit({
  windowMs: 10 * 60_000, limit: max, standardHeaders: 'draft-7', legacyHeaders: false,
  keyGenerator: (req) => String(req.user!._id),
});
const unavailable = () => new AppError(503, 'SELFIE_CHECK_UNAVAILABLE', 'The selfie check is temporarily unavailable. Try again in a moment.');


liveSelfieRouter.use((req, res, next) => {
  res.set('Cache-Control', 'private, no-store');
  if (!env.DISCOVER_SELFIE_ENABLED) return next(notFound('Selfie verification is not available'));
  next();
}, requireAuth, (req, _res, next) => {
  if (!liveSelfieAvailable(String(req.user!._id))) return next(notFound('Selfie verification is not available'));
  next();
});

liveSelfieRouter.post('/prepare', limit(6), asyncHandler(async (req, res) => {
  const account = req.user!, photo = account.photos[0];
  const owner = String(account._id);
  if (!account.onboarded || !photo || !ownsProfilePhotoId(photo.publicId, owner)) {
    throw forbidden('Add your main profile photo before verifying it.', 'ADD_PROFILE_PHOTO');
  }
  if (req.body?.consent !== 'live-selfie-v1') throw badRequest('Agree to the selfie check first.', 'SELFIE_CONSENT_REQUIRED');
  if (active) throw unavailable();
  active = true;
  let jpeg: Uint8Array | undefined;
  let vector: Float32Array | undefined;
  try {
    try {
      const { uploadVersion } = await verifyImageUpload(photo.publicId, { timeout: 6500 });
      if (!uploadVersion || !Number.isSafeInteger(uploadVersion) || uploadVersion <= 0) throw Error('Unversioned asset');
      jpeg = await readProfileJpeg(photo.publicId, uploadVersion);
      vector = await prepareSelfieReference(jpeg);
    } catch {
      throw unavailable();
    }
    if (!vector) throw selfieCaptureError('profile-face');
    if (req.aborted || res.destroyed) return;
    const reference = references.put(owner, photo.publicId, vector);
    if (!reference) throw unavailable();
    vector = undefined; // store owns the buffer now; it wipes on replacement/expiry.
    res.json({ reference });
  } finally {
    jpeg?.fill(0);
    vector?.fill(0);
    active = false;
  }
}));

liveSelfieRouter.post('/challenge', limit(8), asyncHandler(async (req, res) => {
  const account = req.user!, photo = account.photos[0];
  if (!account.onboarded || !photo || !ownsProfilePhotoId(photo.publicId, String(account._id))) {
    throw forbidden('Add your main profile photo before verifying it.', 'ADD_PROFILE_PHOTO');
  }
  if (req.body?.consent !== 'live-selfie-v1') throw badRequest('Agree to the selfie check first.', 'SELFIE_CONSENT_REQUIRED');
  const digest = req.body?.frontDigest;
  if (typeof digest !== 'string' || !/^[a-f0-9]{64}$/.test(digest)) {
    throw badRequest('Retake the first camera shot.', 'SELFIE_CAPTURE_RETRY');
  }
  const reference = req.body?.reference;
  if (reference !== undefined && (typeof reference !== 'string' ||
      !references.has(String(account._id), reference, photo.publicId))) {
    throw badRequest('The profile-photo check expired. Start a new selfie check.', 'SELFIE_SESSION_EXPIRED');
  }
  const c = challenges.issue(String(account._id), photo.publicId, digest, reference);
  if (!c) throw unavailable();
  // Warm the comparison models during the guided turn, rather than after upload.
  // Scope this to one authorized, rate-limited challenge; never warm photos here.
  void loadSelfieModels().catch(() => undefined);
  res.json({ challenge: c.id, direction: c.direction, expiresAt: c.expires });
}));

export const SELFIE_BACKGROUND_MS = 10 * 60_000;
const RESULT_VISIBLE_MS = 24 * 60 * 60_000;
const mismatchMessage = 'The selfie didn’t match your main photo. Try again or change your photo.';
const retryMessage = 'No result came back. This isn’t a rejection. Start a new check.';

export function visibleSelfieJob(job: SelfieJob | undefined, photoId: string | undefined, now: number, id?: string) {
  if (!job || job.photoId !== photoId || (id && id !== job.id) ||
      job.deadline.getTime() + RESULT_VISIBLE_MS <= now) return { state: 'none' as const };
  const expired = job.state === 'pending' && job.deadline.getTime() <= now;
  return {
    id: job.id, state: expired ? 'retry' as const : job.state,
    deadline: job.deadline.toISOString(),
    message: expired ? retryMessage : job.message,
  };
}

liveSelfieRouter.get('/status', limit(220), asyncHandler(async (req, res) => {
  const id = req.query.id;
  if (id !== undefined && (typeof id !== 'string' || !/^[\w-]{24}$/.test(id))) {
    throw badRequest('Start a new selfie check.', 'SELFIE_SESSION_EXPIRED');
  }
  const account = await User.findById(req.user!._id).select('+selfieJob');
  if (!account) throw notFound();
  const status = visibleSelfieJob(account.selfieJob, account.photos[0]?.publicId, Date.now(), id);
  if (status.state === 'verified' && account.photos[0]?.selfieMatchRevision !== LIVE_SELFIE_REVISION) {
    res.json({ state: 'none' });
    return;
  }
  res.json({ ...status, ...(status.state === 'verified' ? { user: toMe(account) } : {}) });
}));

async function compareCaptured(photoId: string, images: readonly [Uint8Array, Uint8Array], direction: Parameters<typeof compareLiveSelfie>[3],
    prepared?: Float32Array) {
  let profileBytes: Uint8Array | undefined;
  let issue: CaptureIssue | undefined;
  try {
    if (!prepared) {
      const { uploadVersion } = await verifyImageUpload(photoId, { timeout: 6500 });
      if (!uploadVersion || !Number.isSafeInteger(uploadVersion) || uploadVersion <= 0) throw Error('Unversioned asset');
      profileBytes = await readProfileJpeg(photoId, uploadVersion);
    }
    const verdict = await compareLiveSelfie(prepared ?? profileBytes!, images[0], images[1], direction, (value) => { issue = value; });
    return { verdict, issue };
  } catch {
    throw unavailable();
  } finally {
    profileBytes?.fill(0);
  }
}

const verifiedPhoto = {
  'photos.0.selfieMatchRevision': LIVE_SELFIE_REVISION,
  'photos.0.faceCheckRevision': PROFILE_FACE_REVISION,
};

// Only latest status is durable. Raw captures and the reference never enter
// MongoDB or a retry queue and are wiped before the worker releases its slot.
async function runInBackground(owner: IUser['_id'], job: SelfieJob, body: Buffer,
    images: readonly [Uint8Array, Uint8Array], direction: Parameters<typeof compareLiveSelfie>[3],
    prepared?: Float32Array) {
  let state: SelfieJob['state'] = 'retry';
  let message = retryMessage;
  try {
    const { verdict, issue } = await compareCaptured(job.photoId, images, direction, prepared);
    if (verdict === 'match') state = 'verified';
    if (verdict === 'mismatch') { state = 'rejected'; message = mismatchMessage; }
    if (verdict === 'capture') message = selfieCaptureError(issue).message;
  } catch {
    // Preserve an explicit retry rather than presenting an outage as a mismatch.
  } finally {
    body.fill(0);
    prepared?.fill(0);
    active = false;
  }
  try {
    await User.updateOne(
      { _id: owner, 'photos.0.publicId': job.photoId, 'selfieJob.id': job.id,
        'selfieJob.state': 'pending', 'selfieJob.deadline': { $gt: new Date() } },
      { $set: { 'selfieJob.state': state, ...(state === 'verified' ? verifiedPhoto : { 'selfieJob.message': message }) } },
    );
  } catch {
    // A write failure leaves a deadline-bounded pending result; never log images.
  }
}

const rawCaptures = express.raw({ type: 'application/octet-stream', limit: 4 + 2 * maxSelfieJpeg, inflate: false });
liveSelfieRouter.post('/submit', limit(6),
  (req, res, next) => rawCaptures(req, res, (err?: { status?: number }) => {
    // Never pass body-parser exceptions with raw payloads to the logger.
    if (err) return next(err.status === 413
      ? new AppError(413, 'SELFIE_CAPTURE_TOO_LARGE', 'Retake the photos and try again.')
      : badRequest('Retake both camera shots.', 'SELFIE_CAPTURE_RETRY'));
    next();
  }),
  asyncHandler(async (req, res) => {
    const account = req.user!, profile = account.photos[0];
    const body = Buffer.isBuffer(req.body) ? req.body : undefined;
    let prepared: Float32Array | undefined;
    let working = false;
    let backgroundOwnsBuffers = false;
    try {
      const id = req.get('x-selfie-challenge') ?? '';
      if (!profile || !ownsProfilePhotoId(profile.publicId, String(account._id)) ||
          !/^[\w-]{24}$/.test(id)) throw badRequest('Start a new selfie check.', 'SELFIE_SESSION_EXPIRED');
      if (active) throw unavailable();
      const challenge = challenges.consume(String(account._id), id, profile.publicId);
      if (!challenge) throw badRequest('Start a new selfie check.', 'SELFIE_SESSION_EXPIRED');
      const images = body && splitCaptures(body);
      if (!images || createHash('sha256').update(images[0]).digest('hex') !== challenge.digest) throw badRequest('Retake both camera shots.', 'SELFIE_CAPTURE_RETRY');
      if (challenge.reference) {
        prepared = references.consume(String(account._id), challenge.reference, profile.publicId);
        if (!prepared) throw badRequest('The profile-photo check expired. Start a new selfie check.', 'SELFIE_SESSION_EXPIRED');
      }
      working = active = true;
      if (req.query.mode === 'background') {
        const now = new Date();
        const job: SelfieJob = {
          id, photoId: challenge.publicId, state: 'pending',
          deadline: new Date(now.getTime() + SELFIE_BACKGROUND_MS),
        };
        const saved = await User.updateOne({
          _id: account._id, 'photos.0.publicId': job.photoId,
          $or: [
            { 'selfieJob.state': { $ne: 'pending' } },
            { 'selfieJob.deadline': { $lte: now } },
            { 'selfieJob.photoId': { $ne: job.photoId } },
          ],
        }, { $set: { selfieJob: job } });
        if (saved.matchedCount !== 1) throw conflict('A check is already running or your photo changed. Reopen verification to see its status.', 'SELFIE_JOB_NOT_STARTED');
        backgroundOwnsBuffers = true;
        void runInBackground(account._id, job, body!, images, challenge.direction, prepared);
        if (!res.destroyed) res.status(202).json(visibleSelfieJob(job, job.photoId, now.getTime()));
        return;
      }
      const { verdict, issue } = await compareCaptured(profile.publicId, images, challenge.direction, prepared);
      if (verdict === 'capture') throw selfieCaptureError(issue);
      if (verdict === 'mismatch') throw badRequest(mismatchMessage, 'SELFIE_NOT_MATCHED');
      const user = await User.findOneAndUpdate({ _id: account._id, 'photos.0.publicId': challenge.publicId },
        { $set: verifiedPhoto }, { new: true });
      if (!user) throw conflict('Your main photo changed. Start a new selfie check.', 'SELFIE_PHOTO_CHANGED');
      res.json({ user: toMe(user) });
    } finally {
      if (!backgroundOwnsBuffers) {
        body?.fill(0);
        prepared?.fill(0);
        if (working) active = false;
      }
    }
  }),
);
