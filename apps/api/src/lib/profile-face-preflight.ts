import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { encode } from 'jpeg-js';
import { cloudinary } from '../config/cloudinary';
import { env } from '../config/env';
import { logger } from '../config/logger';
import { verifyProfileFace, type FaceCheckStage } from './profile-face';
import { AppError } from './errors';
import { checkProfileJpeg, type FaceControlStats } from './profile-face-detector';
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
  const prefix = `f2s/diagnostics/profile-face-preflight-${randomUUID()}`;
  const attempted = new Map<string, boolean>();
  let stage = 'fixture';
  let substage: FaceCheckStage | undefined;
  let httpStatus: number | undefined;
  let sourceControl: FaceControlStats | undefined;
  let deliveredControl: FaceControlStats | undefined;
  // Numeric aggregates are allowed only for the known, disposable controls.
  // Normal user uploads never provide these callbacks.
  const diagnose = (next: FaceCheckStage, status?: number) => {
    substage = next;
    httpStatus = status !== undefined && Number.isInteger(status) && status >= 300 && status <= 599 ? status : undefined;
  };
  let timer: ReturnType<typeof setTimeout> | undefined;
  let expired = false;
  const deadline = new Promise<never>((_, reject) => {
    timer = setTimeout(() => { expired = true; reject(new Error('preflight deadline')); }, 45_000);
    timer.unref();
  });
  const expectActive = () => { if (expired) throw new Error('preflight deadline'); };

  const checkRemote = async (kind: 'positive' | 'negative', image: Buffer) => {
    const publicId = `${prefix}-${kind}`;
    stage = `${kind}-upload`;
    attempted.set(publicId, false);
    const response = await cloudinary.uploader.upload(`data:image/jpeg;base64,${image.toString('base64')}`, {
      ...ASSET_OPTIONS,
      public_id: publicId,
      overwrite: false,
      ...(env.CLOUDINARY_MODERATION ? { moderation: env.CLOUDINARY_MODERATION } : {}),
    }).finally(() => { attempted.set(publicId, true); });
    expectActive();
    if (response.public_id !== publicId) throw new Error('Unexpected diagnostic asset identity');
    stage = `${kind}-metadata`;
    const { uploadVersion } = await verifyImageUpload(publicId, { timeout: TIMEOUT });
    expectActive();
    stage = kind;
    deliveredControl = undefined;
    try {
      await verifyProfileFace(publicId, uploadVersion, diagnose, (stats) => { deliveredControl = stats; });
    } catch (error) {
      if (kind === 'negative' && error instanceof AppError && error.code === 'PROFILE_PHOTO_NO_CLEAR_FACE') return;
      throw error;
    }
    if (kind === 'negative') throw new Error('Hosted negative control accepted');
  };

  const check = async () => {
    const fixture = await readFixture();
    expectActive();
    stage = 'local-positive';
    if (!await checkProfileJpeg(fixture, diagnose, (stats) => { sourceControl = stats; })) throw new Error('Local positive control rejected');
    expectActive();
    const blank = encode({ width: 192, height: 192, data: Buffer.alloc(192 ** 2 * 4, 180) }, 85).data;
    stage = 'local-negative';
    if (await checkProfileJpeg(blank, diagnose)) throw new Error('Local negative control accepted');
    expectActive();
    await checkRemote('positive', fixture);
    expectActive();
    await checkRemote('negative', blank);
  };

  let failedAt: string | undefined;
  let cleanupFailed = false;
  try {
    await Promise.race([check(), deadline]);
  } catch {
    failedAt = expired ? 'timeout' : stage;
  } finally {
    if (timer) clearTimeout(timer);
    const cleaned = await Promise.all([...attempted.keys()].map(async (publicId) => {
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
        return attempted.get(publicId) === true && ['ok', 'not found'].includes(result.result);
      } catch {
        return false;
      } finally {
        if (cleanupTimer) clearTimeout(cleanupTimer);
      }
    }));
    cleanupFailed = cleaned.some((ok) => !ok);
  }
  if (failedAt || cleanupFailed) {
    logger.warn({
      status: 'failed', stage: failedAt ?? 'cleanup', cleanup: cleanupFailed ? 'unconfirmed' : 'ok',
      ...(failedAt === 'positive' && substage === 'face-criteria' ? { sourceControl, deliveredControl } : {}),
      ...((failedAt === 'positive' || failedAt === 'negative' || failedAt === 'local-positive' || failedAt === 'local-negative' || failedAt === 'timeout') &&
        substage ? { substage, ...(httpStatus !== undefined ? { httpStatus } : {}) } : {}),
    },
      'Profile photo preflight');
  } else {
    logger.info({ status: 'passed', cleanup: 'ok' }, 'Profile photo preflight');
  }
}
