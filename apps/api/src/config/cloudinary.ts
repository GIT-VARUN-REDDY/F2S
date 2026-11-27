import { v2 as cloudinary } from 'cloudinary';
import { env } from './env';

cloudinary.config({
  cloud_name: env.CLOUDINARY_CLOUD_NAME,
  api_key: env.CLOUDINARY_API_KEY,
  api_secret: env.CLOUDINARY_API_SECRET,
  secure: true,
});

export { cloudinary };

export const UPLOAD_ENDPOINT = (resourceType: 'image' | 'video') =>
  `https://api.cloudinary.com/v1_1/${env.CLOUDINARY_CLOUD_NAME}/${resourceType}/upload`;

/** Delivery URL builders. Pure string work — no network calls. */
export const imageUrls = (publicId: string) => ({
  url: cloudinary.url(publicId, {
    secure: true,
    transformation: [{ width: 840, height: 1120, crop: 'fill', gravity: 'auto', quality: 'auto', fetch_format: 'auto' }],
  }),
  thumb: cloudinary.url(publicId, {
    secure: true,
    transformation: [{ width: 160, height: 160, crop: 'fill', gravity: 'face', quality: 'auto', fetch_format: 'auto' }],
  }),
  full: cloudinary.url(publicId, {
    secure: true,
    transformation: [{ width: 1600, crop: 'limit', quality: 'auto', fetch_format: 'auto' }],
  }),
});

export const chatImageUrl = (publicId: string) =>
  cloudinary.url(publicId, {
    secure: true,
    transformation: [{ width: 960, crop: 'limit', quality: 'auto', fetch_format: 'auto' }],
  });

export const voiceUrl = (publicId: string) =>
  cloudinary.url(publicId, { secure: true, resource_type: 'video', format: 'mp3' });

export const signedPrivateUrl = (publicId: string) =>
  cloudinary.url(publicId, { secure: true, type: 'authenticated', sign_url: true, transformation: [{ width: 900, crop: 'limit' }] });

/** Best-effort deletion; never throws. */
export async function destroyAssets(publicIds: string[], resourceType: 'image' | 'video' = 'image', type: 'upload' | 'authenticated' = 'upload') {
  if (publicIds.length === 0) return;
  try {
    await cloudinary.api.delete_resources(publicIds, { resource_type: resourceType, type });
  } catch {
    /* ignore — orphaned assets are swept by Cloudinary retention rules */
  }
}

export async function destroyFolder(prefix: string) {
  try {
    await Promise.all([
      cloudinary.api.delete_resources_by_prefix(prefix, { resource_type: 'image' }),
      cloudinary.api.delete_resources_by_prefix(prefix, { resource_type: 'video' }),
    ]);
  } catch {
    /* ignore */
  }
}
