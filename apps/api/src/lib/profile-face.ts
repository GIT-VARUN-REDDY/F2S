import { cloudinary } from '../config/cloudinary';
import { env } from '../config/env';
import { AppError, badRequest } from './errors';
import { checkProfileJpeg, type FaceControlStats } from './profile-face-detector';

const MAX_JPEG_BYTES = 1_048_576;
let checking = false;

export type FaceCheckStage = 'concurrency' | 'version' | 'delivery-url' | 'delivery-connect' |
  'delivery-http' | 'delivery-mime' | 'delivery-size' | 'delivery-body' | 'jpeg-decode' |
  'jpeg-dimensions' | 'model-load' | 'model-inference' | 'face-criteria';
type FaceCheckDiagnostic = (stage: FaceCheckStage, httpStatus?: number) => void;

/** Read only an existing, versioned photo transformed to a small JPEG by our media host. */
export async function readProfileJpeg(publicId: string, version: number, diagnostic?: FaceCheckDiagnostic): Promise<Uint8Array> {
  diagnostic?.('delivery-url');
  const url = new URL(cloudinary.url(publicId, {
    secure: true,
    version,
    sign_url: true,
    format: 'jpg',
    // Cloudinary honors image EXIF by default. Explicit a_auto rotated our untagged portrait.
    transformation: [{ width: 640, height: 640, crop: 'limit', quality: 85 }],
  }));
  if (url.protocol !== 'https:' || url.hostname !== 'res.cloudinary.com' ||
      !url.pathname.startsWith(`/${env.CLOUDINARY_CLOUD_NAME}/image/upload/`)) throw new Error('Invalid media host');
  diagnostic?.('delivery-connect');
  const response = await fetch(url, { signal: AbortSignal.timeout(6_500), redirect: 'error' });
  const responseIssue = !response.ok ? 'delivery-http'
    : !/^image\/jpeg(?:;|$)/i.test(response.headers.get('content-type') ?? '') ? 'delivery-mime'
      : Number(response.headers.get('content-length')) > MAX_JPEG_BYTES ? 'delivery-size'
        : !response.body ? 'delivery-body' : undefined;
  if (responseIssue) {
    diagnostic?.(responseIssue, responseIssue === 'delivery-http' ? response.status : undefined);
    await response.body?.cancel().catch(() => undefined);
    throw new Error('Unexpected media response');
  }
  diagnostic?.('delivery-body');
  const reader = response.body!.getReader();
  const chunks: Uint8Array[] = [];
  let size = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > MAX_JPEG_BYTES) {
        diagnostic?.('delivery-size');
        throw new Error('Photo exceeds face check limit');
      }
      chunks.push(value);
    }
    return Buffer.concat(chunks, size);
  } finally {
    await reader.cancel().catch(() => undefined);
    reader.releaseLock();
  }
}

function unavailable() {
  return new AppError(503, 'PROFILE_PHOTO_CHECK_UNAVAILABLE', 'The photo check is temporarily unavailable. Please try again.');
}

export async function verifyProfileFace(
  publicId: string,
  version: number | undefined,
  diagnostic?: FaceCheckDiagnostic,
  observeControl?: (stats: FaceControlStats) => void,
): Promise<void> {
  diagnostic?.('concurrency');
  if (checking) throw unavailable();
  diagnostic?.('version');
  if (typeof version !== 'number' || !Number.isSafeInteger(version) || version <= 0) throw unavailable();
  checking = true;
  let pass: boolean;
  let quality: FaceControlStats | undefined;
  let jpeg: Uint8Array | undefined;
  try {
    jpeg = await readProfileJpeg(publicId, version, diagnostic);
    pass = await checkProfileJpeg(jpeg, diagnostic, (stats) => {
      quality = stats;
      observeControl?.(stats);
    });
  } catch {
    throw unavailable();
  } finally {
    jpeg?.fill(0);
    checking = false;
  }
  if (!pass) {
    if (quality && quality.otherFaces > 0) {
      throw badRequest('We found more than one face. Choose a photo with only you in it.', 'PROFILE_PHOTO_NO_CLEAR_FACE');
    }
    if (quality && quality.bestShortSidePixels > 0 &&
        quality.bestShortSidePixels < Math.max(48, Math.min(quality.width, quality.height) * .20)) {
      throw badRequest('Your face looks too small in this photo. Choose a closer head-and-shoulders photo with your full face visible.', 'PROFILE_PHOTO_NO_CLEAR_FACE');
    }
    throw badRequest('We couldn’t detect one clear face. Choose a front-facing photo without a heavy filter, crop or shadow across your face.', 'PROFILE_PHOTO_NO_CLEAR_FACE');
  }
}
