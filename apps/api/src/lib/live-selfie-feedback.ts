import { AppError, badRequest } from './errors';
import type { CaptureIssue } from './live-selfie-models';

// Stable, actionable categories; never echo biometric scores, IDs or raw model errors.
export function selfieCaptureError(issue?: CaptureIssue): AppError {
  switch (issue) {
    case 'profile-face': return badRequest('We couldn’t locate one clear face in your main profile photo. Choose a recent, unfiltered head-and-shoulders photo with nobody else in it.', 'SELFIE_PROFILE_FACE');
    case 'front-face': return badRequest('The straight-ahead frame didn’t show one clear face. Center your whole face and face a light source.', 'SELFIE_FRONT_FACE');
    case 'turned-face': return badRequest('Part of your face wasn’t clear during the turn. Keep both eyes in frame and turn more slowly.', 'SELFIE_TURN_FACE');
    case 'turn': return badRequest('The camera frames didn’t confirm the requested turn. Look straight first, then move your head slowly in the arrow’s direction, not the phone.', 'SELFIE_TURN_RETRY');
    case 'live': return badRequest('We couldn’t confirm a live camera capture. Face a light source, avoid glare or filters, and try the camera check again.', 'SELFIE_LIVE_RETRY');
    default: return badRequest('The camera check did not complete. Start a new selfie check.', 'SELFIE_CAPTURE_RETRY');
  }
}
