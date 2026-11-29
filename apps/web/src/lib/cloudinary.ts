import type { UploadKind } from '@f2s/shared';
import { endpoints } from './api';

export interface UploadResult {
  publicId: string;
  width: number;
  height: number;
  duration?: number;
}

const MAX_IMAGE_BYTES = 12 * 1024 * 1024;
const MAX_EDGE = 2400;

/**
 * Downscales big photos in the browser before upload: faster for the person, cheaper for us, and it
 * strips most metadata. If the browser can't decode the file (HEIC outside Safari), the original is sent
 * as-is and Cloudinary converts it.
 */
export async function prepareImage(file: File): Promise<Blob> {
  if (file.size > MAX_IMAGE_BYTES * 2) throw new Error('That photo is too large. Choose one under 24 MB.');
  if (file.type === 'image/gif' && file.size <= MAX_IMAGE_BYTES) return file;
  try {
    const bitmap = await createImageBitmap(file);
    const scale = Math.min(1, MAX_EDGE / Math.max(bitmap.width, bitmap.height));
    if (scale === 1 && file.size <= MAX_IMAGE_BYTES && /jpe?g|webp/.test(file.type)) {
      bitmap.close();
      return file;
    }
    const canvas = document.createElement('canvas');
    canvas.width = Math.round(bitmap.width * scale);
    canvas.height = Math.round(bitmap.height * scale);
    canvas.getContext('2d')!.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    bitmap.close();
    const blob = await new Promise<Blob | null>((res) => canvas.toBlob(res, 'image/jpeg', 0.88));
    if (blob) return blob;
  } catch {
    /* fall through to the original */
  }
  if (file.size > MAX_IMAGE_BYTES) throw new Error('That photo is too large. Choose one under 12 MB.');
  return file;
}

/** Direct, signed upload to Cloudinary. Our servers never touch the file. */
export async function uploadToCloudinary(
  kind: UploadKind,
  body: Blob,
  onProgress?: (fraction: number) => void,
): Promise<UploadResult> {
  const sig = await endpoints.signUpload(kind);
  const form = new FormData();
  for (const [k, v] of Object.entries(sig.fields)) form.append(k, String(v));
  form.append('file', body);

  return new Promise<UploadResult>((resolve, reject) => {
    const xhr = new XMLHttpRequest();
    xhr.open('POST', sig.uploadUrl);
    xhr.upload.onprogress = (e) => e.lengthComputable && onProgress?.(e.loaded / e.total);
    xhr.onerror = () => reject(new Error('Upload failed. Check your connection and try again.'));
    xhr.onload = () => {
      let json: { public_id?: string; width?: number; height?: number; duration?: number; error?: { message?: string } } = {};
      try {
        json = JSON.parse(xhr.responseText);
      } catch {
        /* handled below */
      }
      if (xhr.status >= 200 && xhr.status < 300 && json.public_id) {
        resolve({ publicId: json.public_id, width: json.width ?? 0, height: json.height ?? 0, duration: json.duration });
      } else {
        reject(new Error(json.error?.message ?? 'Upload failed. Please try another file.'));
      }
    };
    xhr.send(form);
  });
}

export async function uploadImage(kind: Exclude<UploadKind, 'chat_voice'>, file: File, onProgress?: (f: number) => void) {
  return uploadToCloudinary(kind, await prepareImage(file), onProgress);
}
