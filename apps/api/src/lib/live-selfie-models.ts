import { createHash } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { inspectProfileJpeg } from './profile-face-detector';

const names = ['face_recognition_sface_2021dec_int8.onnx', 'anti-spoof-mn3.onnx'] as const;
const digests = ['2b0e941e6f16cc048c20aee0c8e31f569118f65d702914540f7bfdc14048d78a',
  'c4c99af04603b62d7e44f6f4daeb33e0daeccc696008c0b1d62f6f5cebbb3262'] as const;
type ModelRuntime = typeof import('onnxruntime-web');
type Session = import('onnxruntime-web').InferenceSession;
let pending: Promise<readonly [ModelRuntime, Session, Session]> | undefined;

export function loadSelfieModels() {
  return pending ??= (async () => {
    const runtime = await import('onnxruntime-web');
    runtime.env.wasm.numThreads = 1;
    runtime.env.logLevel = 'error';
    const start = async (i: 0 | 1) => {
      const file = await readFile(new URL(`../models/${names[i]}`, import.meta.url)).catch((e: NodeJS.ErrnoException) => {
        if (e.code !== 'ENOENT') throw e;
        return readFile(new URL(`../../models/${names[i]}`, import.meta.url));
      });
      if (createHash('sha256').update(file).digest('hex') !== digests[i]) throw Error('Selfie model integrity error');
      return runtime.InferenceSession.create(file, { executionProviders: ['wasm'] });
    };
    const similarity = await start(0);
    try { return [runtime, similarity, await start(1)] as const; }
    catch (e) { await similarity.release(); throw e; }
  })().catch((e: unknown) => { pending = undefined; throw e; });
}

type Face = NonNullable<Awaited<ReturnType<typeof inspectProfileJpeg>>>;
const reference = [38.2946, 51.6963, 73.5318, 51.5014, 56.0252, 71.7366, 41.5493, 92.3655, 70.7299, 92.2041];

function alignment(points: readonly number[]) {
  const mean = (values: readonly number[], axis: number) =>
    values.filter((_, i) => i % 2 === axis).reduce((a, b) => a + b, 0) / 5;
  const x = mean(reference, 0), y = mean(reference, 1), u = mean(points, 0), v = mean(points, 1);
  let a = 0, b = 0, norm = 0;
  for (let i = 0; i < 10; i += 2) {
    const dx = reference[i]! - x, dy = reference[i + 1]! - y;
    const du = points[i]! - u, dv = points[i + 1]! - v;
    a += dx * du + dy * dv;
    b += dx * dv - dy * du;
    norm += dx * dx + dy * dy;
  }
  a /= norm; b /= norm;
  return (px: number, py: number) => [u + a * (px - x) - b * (py - y), v + b * (px - x) + a * (py - y)];
}

function pixels(face: Face, size: number, coords: (x: number, y: number) => number[], spoof: boolean) {
  const { width, height, data } = face.image;
  const output = new Float32Array(size * size * 3);
  const mean = [151.2405, 119.595, 107.8395], scale = [63.0105, 56.457, 55.0035];
  const at = (i: number, j: number, channel: number) =>
    i >= 0 && i < width && j >= 0 && j < height ? data[(j * width + i) * 3 + channel]! : 0;
  for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) {
    const [rx, ry] = coords(x, y) as [number, number];
    const [px, py] = face.rotation === 90 ? [ry, height - 1 - rx]
      : face.rotation === 270 ? [width - 1 - ry, rx]
        : face.rotation === 180 ? [width - 1 - rx, height - 1 - ry] : [rx, ry];
    const ix = Math.floor(px), iy = Math.floor(py);
    const fx = px - ix, fy = py - iy;
    for (let c = 0; c < 3; c++) {
      const value = (at(ix, iy, c) * (1 - fx) + at(ix + 1, iy, c) * fx) * (1 - fy)
        + (at(ix, iy + 1, c) * (1 - fx) + at(ix + 1, iy + 1, c) * fx) * fy;
      output[c * size * size + y * size + x] = spoof ? (value - mean[c]!) / scale[c]! : value;
    }
  }
  return output;
}

async function run(ort: ModelRuntime, model: Session, data: Float32Array, size: number, length: number) {
  const t = new ort.Tensor('float32', data, [1, 3, size, size]);
  const outputs = await model.run({ [model.inputNames[0]!]: t }).finally(() => { t.dispose(); data.fill(0); });
  try {
    const output = outputs[model.outputNames[0]!]?.data;
    if (!(output instanceof Float32Array) || output.length !== length || !output.every(Number.isFinite)) throw Error('Unexpected model output');
    return new Float32Array(output);
  } finally {
    for (const item of Object.values(outputs)) { if (item.data instanceof Float32Array) item.data.fill(0); item.dispose(); }
  }
}

export function cosine(a: Float32Array, b: Float32Array) {
  let xy = 0, xx = 0, yy = 0;
  for (let i = 0; i < a.length; i++) { xy += a[i]! * b[i]!; xx += a[i]! ** 2; yy += b[i]! ** 2; }
  return xx && yy ? xy / Math.sqrt(xx * yy) : -1;
}

export function pose(points: readonly number[]) {
  const dx = points[2]! - points[0]!, dy = points[3]! - points[1]!;
  return ((points[4]! - points[0]!) * dx + (points[5]! - points[1]!) * dy) / (dx * dx + dy * dy) - 0.5;
}

export async function prepareSelfieReference(jpeg: Uint8Array): Promise<Float32Array | undefined> {
  const face = await inspectProfileJpeg(jpeg);
  try {
    const landmarks = face?.box.landmarks;
    if (!face || !landmarks?.every(Number.isFinite)) return;
    const [ort, identity] = await loadSelfieModels();
    const vector = await run(ort, identity, pixels(face, 112, alignment(landmarks), false), 112, 128);
    if (vector.some((value) => value !== 0)) return vector;
    vector.fill(0);
  } finally {
    face?.image.data.fill(0);
  }
}

export type SelfieVerdict = 'match' | 'mismatch' | 'capture';

export type CaptureIssue = 'profile-face' | 'front-face' | 'turned-face' | 'turn' | 'live';

export async function compareLiveSelfie(profile: Uint8Array | Float32Array, straight: Uint8Array, turning: Uint8Array,
  direction: -1 | 1, onIssue?: (issue: CaptureIssue) => void): Promise<SelfieVerdict> {
  const capture = (issue: CaptureIssue) => { onIssue?.(issue); return 'capture' as const; };
  const faces: Face[] = [], vectors: Float32Array[] = [];
  try {
    const prepared = profile instanceof Float32Array;
    if (prepared) vectors.push(profile);
    const inputs: Array<readonly [Uint8Array, CaptureIssue]> = [[straight, 'front-face'], [turning, 'turned-face']];
    if (!prepared) inputs.unshift([profile, 'profile-face']);
    for (const [image, issue] of inputs) {
      const face = await inspectProfileJpeg(image, undefined, undefined, issue !== 'profile-face');
      if (face) faces.push(face);
      if (!face?.box.landmarks?.every(Number.isFinite)) return capture(issue);
    }
    const a = faces[prepared ? 0 : 1]!, b = faces[prepared ? 1 : 2]!;
    const neutral = pose(a.box.landmarks!), side = pose(b.box.landmarks!);
    if (!Number.isFinite(neutral) || !Number.isFinite(side) || Math.abs(neutral) > 0.16 || (side - neutral) * direction < 0.12) return capture('turn');
    const [ort, identity, spoof] = await loadSelfieModels();
    for (const f of [a, b]) {
      const { x, y, w, h } = f.box;
      const live = await run(ort, spoof, pixels(f, 128, (i, j) => [x + i * w / 127, y + j * h / 127], true), 128, 2);
      const credible = live[0]! >= 0.90 && live[1]! <= 0.10;
      live.fill(0);
      if (!credible) return capture('live');
    }
    for (const f of [p, a, b]) vectors.push(await run(ort, identity,
      pixels(f, 112, alignment(f.box.landmarks!), false), 112, 128));
    // Pilot thresholds, not deployment-grade operating points; calibrate on consented devices.
    return cosine(vectors[0]!, vectors[1]!) >= 0.49 && cosine(vectors[0]!, vectors[2]!) >= 0.42 &&
      cosine(vectors[1]!, vectors[2]!) >= 0.49 ? 'match' : 'mismatch';
  } finally {
    for (const f of faces) f.image.data.fill(0);
    for (const v of vectors) v.fill(0);
  }
}
