import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { encode } from 'jpeg-js';
import { cloudinary } from '../config/cloudinary';
import { env } from '../config/env';
import { logger } from '../config/logger';
import { verifyProfileFace, type FaceCheckStage } from './profile-face';
import { checkProfileJpeg } from './profile-face-detector';
import { verifyImageUpload } from './uploads';

const TIMEOUT = 6_500;
const ASSET_OPTIONS = { resource_type: 'image', type: 'upload', timeout: TIMEOUT } as const;
const FIXTURE = 'yunet-public-domain-astronaut.jpg';
let started = false;

async function readFixture(): Promise<Buffer> {
  return readFile(new URL(`../test/fixtures/${FIXTURE}`, import.meta.url)).catch((error: NodeJS.ErrnoException) => {
    if (error.code !== 'ENOENT') throw error;
    return readFile(new URL(`../../test/fixtures/${FIXTURE}`, import.meta.url));
  });
}

/** Run once, after listen, without delaying or exposing API readiness. */
export function startProfileFacePreflight(): void {
  if (started || !env.PROFILE_FACE_PREFLIGHT || env.PROFILE_FACE_GATE_ENABLED) return;
  started = true;
  void runPreflight();
}

export async function runPreflight(): Promise<void> {
  const publicId = `f2s/diagnostics/profile-face-preflight-${randomUUID()}`;
  let uploadAttempted = false;
  let uploaded = false;
  let uploadSettled = false;
  let stage = 'fixture';
  let substage: FaceCheckStage | undefined;
  let httpStatus: number | undefined;
  const diagnose = (next: FaceCheckStage, status?: number) => {
    substage = next;
    httpStatus = status !== undefined && Number.isInteger(status) && status >= 300 && status <= 599 ? status : undefined;
  };
  let timer: ReturnType<typeof setTimeout> | undefined;
  let expired = false;
  const deadline = new Promise<never>((_, reject) => {
    timer = setTimeout(() => { expired = true; reject(new Error('preflight deadline')); }, 25_000);
    timer.unref();
  });
  const expectActive = () => { if (expired) throw new Error('preflight deadline'); };

  const check = async () => {
    const fixture = await readFixture();
    expectActive();
    stage = 'upload';
    uploadAttempted = true;
    const response = await cloudinary.uploader.upload(`data:image/jpeg;base64,${fixture.toString('base64')}`, {
      ...ASSET_OPTIONS,
      public_id: publicId,
      overwrite: false,
      ...(env.CLOUDINARY_MODERATION ? { moderation: env.CLOUDINARY_MODERATION } : {}),
    }).finally(() => { uploadSettled = true; });
    uploaded = response.public_id === publicId;
    expectActive();
    if (!uploaded) throw new Error('Unexpected diagnostic asset identity');
    stage = 'metadata';
    const { uploadVersion } = await verifyImageUpload(publicId, { timeout: TIMEOUT });
    expectActive();
    stage = 'positive';
    await verifyProfileFace(publicId, uploadVersion, diagnose);
    expectActive();
    stage = 'negative';
    const blank = encode({ width: 192, height: 192, data: Buffer.alloc(192 ** 2 * 4, 180) }, 85).data;
    if (await checkProfileJpeg(blank, diagnose)) throw new Error('Negative control accepted');
  };

  let failedAt: string | undefined;
  let cleanupFailed = false;
  try {
    await Promise.race([check(), deadline]);
  } catch {
    failedAt = expired ? 'timeout' : stage;
  } finally {
    if (timer) clearTimeout(timer);
    if (uploadAttempted) {
      let cleanupTimer: ReturnType<typeof setTimeout> | undefined;
      try {
        const timeout = new Promise<never>((_, reject) => {
          cleanupTimer = setTimeout(() => reject(new Error('cleanup deadline')), 8_000);
          cleanupTimer.unref();
        });
        const result = await Promise.race([
          cloudinary.uploader.destroy(publicId, { ...ASSET_OPTIONS, invalidate: true }),
          timeout,
        ]);
        cleanupFailed = !uploadSettled || !['ok', 'not found'].includes(result.result);
      } catch {
        cleanupFailed = true;
      } finally {
        if (cleanupTimer) clearTimeout(cleanupTimer);
      }
    }
  }
  if (failedAt || cleanupFailed) {
    logger.warn({
      status: 'failed', stage: failedAt ?? 'cleanup', cleanup: cleanupFailed ? 'unconfirmed' : 'ok',
      ...((failedAt === 'positive' || failedAt === 'negative' || failedAt === 'timeout') &&
        substage ? { substage, ...(httpStatus !== undefined ? { httpStatus } : {}) } : {}),
    },
      'Profile photo preflight');
  } else {
    logger.info({ status: 'passed', cleanup: 'ok' }, 'Profile photo preflight');
  }
}
