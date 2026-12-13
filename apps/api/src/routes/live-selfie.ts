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
import { User } from '../models/User';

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
    let profileBytes: Uint8Array | undefined;
    let prepared: Float32Array | undefined;
    let working = false;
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
      let verdict;
      let issue: CaptureIssue | undefined;
      try {
        if (!prepared) {
          const { uploadVersion } = await verifyImageUpload(profile.publicId, { timeout: 6500 });
          if (!uploadVersion || !Number.isSafeInteger(uploadVersion) || uploadVersion <= 0) throw Error('Unversioned asset');
          profileBytes = await readProfileJpeg(profile.publicId, uploadVersion);
        }
        verdict = await compareLiveSelfie(prepared ?? profileBytes!, images[0], images[1], challenge.direction, (value) => { issue = value; });
      } catch {
        throw unavailable();
      }
      if (verdict === 'capture') throw selfieCaptureError(issue);
      if (verdict === 'mismatch') throw badRequest('The selfie didn’t match your main photo. Try again or change your photo.', 'SELFIE_NOT_MATCHED');
      const user = await User.findOneAndUpdate({ _id: account._id, 'photos.0.publicId': challenge.publicId },
        { $set: { 'photos.0.selfieMatchRevision': LIVE_SELFIE_REVISION, 'photos.0.faceCheckRevision': PROFILE_FACE_REVISION } }, { new: true });
      if (!user) throw conflict('Your main photo changed. Start a new selfie check.', 'SELFIE_PHOTO_CHANGED');
      res.json({ user: toMe(user) });
    } finally {
      body?.fill(0);
      profileBytes?.fill(0);
      prepared?.fill(0);
      if (working) active = false;
    }
  }),
);
