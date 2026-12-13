import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { decode } from 'jpeg-js';

const MODEL = 'face_detection_yunet_2023mar.onnx';
const MODEL_DIGEST = '8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4';
const SIZE = 640;
const PLANE = SIZE * SIZE;
const STRIDES = [8, 16, 32] as const;

type Runtime = typeof import('onnxruntime-web');
type Session = import('onnxruntime-web').InferenceSession;
let loading: Promise<readonly [Runtime, Session]> | undefined;

async function readModel(): Promise<Buffer> {
  // Sources live one level deeper than tsup's built application.
  return readFile(new URL(`../models/${MODEL}`, import.meta.url)).catch((error: NodeJS.ErrnoException) => {
    if (error.code !== 'ENOENT') throw error;
    return readFile(new URL(`../../models/${MODEL}`, import.meta.url));
  });
}

function loadDetector(): Promise<readonly [Runtime, Session]> {
  if (!loading) {
    loading = (async () => {
      const [ort, model] = await Promise.all([import('onnxruntime-web'), readModel()]);
      if (createHash('sha256').update(model).digest('hex') !== MODEL_DIGEST) throw new Error('Model integrity error');
      // Run on CPU inside this process: no third-party detection, one WASM thread.
      ort.env.wasm.numThreads = 1;
      const session = await ort.InferenceSession.create(model, { executionProviders: ['wasm'] });
      return [ort, session] as const;
    })().catch((error: unknown) => {
      loading = undefined;
      throw error;
    });
  }
  return loading;
}

export interface FaceBox {
  x: number;
  y: number;
  w: number;
  h: number;
  score: number;
  landmarks?: readonly number[];
}

function overlap(a: FaceBox, b: FaceBox): number {
  const width = Math.max(0, Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x));
  const height = Math.max(0, Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y));
  const intersection = width * height;
  return intersection / (a.w * a.h + b.w * b.h - intersection);
}

export interface FaceControlStats {
  width: number;
  height: number;
  aboveFloor: number;
  usable: number;
  bestScorePermille: number;
  bestShortSidePixels: number;
  otherFaces: number;
}

function assessClearFace(boxes: readonly FaceBox[], width: number, height: number,
  observeControl?: (stats: FaceControlStats) => void): { single: boolean; group: boolean; main?: FaceBox } {
  const shortSide = Math.min(width, height);
  const sorted = boxes.filter((b) => {
    if (!Number.isFinite(b.w * b.h) || b.w <= 0 || b.h <= 0 || b.score < 0.78) return false;
    // Keep additional relatively small nearby faces for group-photo rejection,
    // but ignore distant incidental faces and stray padded-area estimates.
    if (Math.min(b.w, b.h) < Math.max(32, shortSide * 0.13)) return false;
    const insideW = Math.min(width, b.x + b.w) - Math.max(0, b.x);
    const insideH = Math.min(height, b.y + b.h) - Math.max(0, b.y);
    return insideW > b.w * 0.85 && insideH > b.h * 0.85;
  }).sort((a, b) => b.score - a.score);
  const first = sorted[0];
  const otherFaces = first ? sorted.slice(1).reduce((total, box) => total + Number(overlap(first, box) < 0.30), 0) : 0;
  if (observeControl) observeControl({
    width, height, aboveFloor: boxes.length, usable: sorted.length,
    bestScorePermille: first ? Math.round(first.score * 1_000) : 0,
    bestShortSidePixels: first ? Math.round(Math.min(first.w, first.h)) : 0,
    otherFaces,
  });
  return {
    single: Boolean(first && first.score >= 0.88 &&
      Math.min(first.w, first.h) >= Math.max(48, shortSide * 0.20) && !otherFaces),
    group: otherFaces > 0,
    main: first,
  };
}

/** YuNet face presence only. No identity, liveness, face embeddings, or similarity comparison. */
type DetectorStage = 'jpeg-decode' | 'jpeg-dimensions' | 'model-load' | 'model-inference' | 'face-criteria';

export async function checkProfileJpeg(jpeg: Uint8Array, diagnostic?: (stage: DetectorStage) => void,
  observeControl?: (stats: FaceControlStats) => void): Promise<boolean> {
  const result = await inspectProfileJpeg(jpeg, diagnostic, observeControl);
  result?.image.data.fill(0);
  return Boolean(result);
}

export async function inspectProfileJpeg(jpeg: Uint8Array, diagnostic?: (stage: DetectorStage) => void,
  observeControl?: (stats: FaceControlStats) => void, uprightOnly = false) {
  diagnostic?.('jpeg-decode');
  const image = decode(jpeg, {
    useTArray: true,
    formatAsRGBA: false,
    tolerantDecoding: false,
    maxResolutionInMP: 1,
    maxMemoryUsageInMB: 16,
  });
  const { width, height, data } = image;
  diagnostic?.('jpeg-dimensions');
  if (width > SIZE || height > SIZE || Math.min(width, height) < 48) return undefined;
  diagnostic?.('model-load');
  const [ort, session] = await loadDetector();
  // Most photos arrive upright after Cloudinary's normal EXIF handling. If
  // the pixels are still sideways, retry bounded quarter-turns without
  // lowering thresholds, cropping, resampling, or saving any new image.
  // A group result in any fallback pass vetoes approval. Two different
  // plausible upright orientations are ambiguous, not proof of one person.
  const input = new Float32Array(PLANE * 3);
  let found: { image: typeof image; rotation: number; box: FaceBox } | undefined;
  for (const rotation of (uprightOnly ? [0] : [0, 270, 90, 180]) as readonly number[]) {
    const rotatedWidth = rotation === 90 || rotation === 270 ? height : width;
    const rotatedHeight = rotation === 90 || rotation === 270 ? width : height;
    if (rotation) input.fill(0);
    for (let y = 0; y < height; y++) {
      for (let x = 0; x < width; x++) {
        const source = (y * width + x) * 3;
        const destination = rotation === 90 ? x * SIZE + height - 1 - y
          : rotation === 270 ? (width - 1 - x) * SIZE + y
            : rotation === 180 ? (height - 1 - y) * SIZE + width - 1 - x
              : y * SIZE + x;
        // OpenCV's reference uses a BGR image, scale 1 and zero-padding.
        input[destination] = data[source + 2]!;
        input[PLANE + destination] = data[source + 1]!;
        input[PLANE * 2 + destination] = data[source]!;
      }
    }
    const assessment = await infer(ort, session, input, rotatedWidth, rotatedHeight, diagnostic,
      rotation === 0 ? observeControl : undefined);
    if (assessment.group) return undefined;
    if (assessment.single && assessment.main) {
      const result = { image, rotation, box: assessment.main };
      if (rotation === 0) return result;
      if (found) return undefined;
      found = result;
    }
    // An exactly flat image is identical under rotation.
    if (rotation === 0 && data.every((value, i) => value === data[i % 3])) return undefined;
  }
  return found;
}

async function infer(ort: Runtime, session: Session, input: Float32Array, width: number, height: number,
  diagnostic?: (stage: DetectorStage) => void, observeControl?: (stats: FaceControlStats) => void) {
  diagnostic?.('model-inference');
  const tensor = new ort.Tensor('float32', input, [1, 3, SIZE, SIZE]);

  const outputs = await session.run({ input: tensor }).finally(() => tensor.dispose());
  try {
    const boxes: FaceBox[] = [];
    for (const step of STRIDES) {
      const cls = outputs[`cls_${step}`]?.data;
      const obj = outputs[`obj_${step}`]?.data;
      const offsets = outputs[`bbox_${step}`]?.data;
      const keypoints = outputs[`kps_${step}`]?.data;
      const cells = SIZE / step;
      if (!(cls instanceof Float32Array) || !(obj instanceof Float32Array) ||
          !(offsets instanceof Float32Array) || cls.length !== cells * cells ||
          obj.length !== cells * cells || offsets.length !== cells * cells * 4) {
        throw new Error('Unexpected YuNet output shape');
      }
      for (let i = 0; i < cls.length; i++) {
        const score = Math.sqrt(Math.max(0, Math.min(1, cls[i]!)) * Math.max(0, Math.min(1, obj[i]!)));
        if (score < 0.78) continue;
        const w = Math.exp(offsets[i * 4 + 2]!) * step;
        const h = Math.exp(offsets[i * 4 + 3]!) * step;
        const cx = ((i % cells) + offsets[i * 4]!) * step;
        const cy = (Math.floor(i / cells) + offsets[i * 4 + 1]!) * step;
        const landmarks = keypoints instanceof Float32Array && keypoints.length === cells * cells * 10
          ? Array.from({ length: 10 }, (_, j) =>
            (keypoints[i * 10 + j]! + (j % 2 ? Math.floor(i / cells) : i % cells)) * step)
          : undefined;
        boxes.push({ x: cx - w / 2, y: cy - h / 2, w, h, score, landmarks });
      }
    }
    diagnostic?.('face-criteria');
    return assessClearFace(boxes, width, height, observeControl);
  } finally {
    for (const tensor of Object.values(outputs)) tensor.dispose();
  }
}
