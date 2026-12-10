import { cloudinary, destroyAssets } from '../config/cloudinary';
import { badRequest } from './errors';

interface ModerationEntry {
  status?: string;
  kind?: string;
}

interface CloudinaryResource {
  width?: number;
  height?: number;
  version?: number;
  moderation?: ModerationEntry[];
}

/**
 * Confirms a client-reported upload really exists in Cloudinary, reads its true dimensions
 * (never trust the client's), and rejects anything the moderation add-on flagged.
 */
export async function verifyImageUpload(publicId: string, options?: { timeout: number }): Promise<{ publicId: string; width: number; height: number; uploadVersion?: number }> {
  let res: CloudinaryResource | null;
  try {
    res = (await cloudinary.api.resource(publicId, { ...options, resource_type: 'image' })) as CloudinaryResource;
  } catch {
    res = null;
  }
  if (!res?.width || !res?.height) {
    throw badRequest('We could not find that upload. Please try again.', 'UPLOAD_MISSING');
  }
  if (res.moderation?.some((m) => m.status === 'rejected')) {
    await destroyAssets([publicId]);
    throw badRequest('That photo did not pass our safety check. Please choose a different one.', 'PHOTO_REJECTED');
  }
  return { publicId, width: res.width, height: res.height, uploadVersion: res.version };
}

/** Public ids are folder-scoped per owner; this is the single gate that enforces it. */
export const ownsPublicId = (publicId: string, folderPrefix: string) =>
  publicId.startsWith(`${folderPrefix}/`) && !publicId.includes('..');
