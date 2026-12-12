import { createHash } from 'node:crypto';
import { mkdir, readFile, writeFile } from 'node:fs/promises';

// Use exact bytes only, with a host-independent integrity check.
const models = [
  ['face_recognition_sface_2021dec_int8.onnx', 'https://media.githubusercontent.com/media/opencv/opencv_zoo/main/models/face_recognition_sface/face_recognition_sface_2021dec_int8.onnx', '2b0e941e6f16cc048c20aee0c8e31f569118f65d702914540f7bfdc14048d78a'],
  ['anti-spoof-mn3.onnx', 'https://storage.openvinotoolkit.org/repositories/open_model_zoo/public/2022.1/anti-spoof-mn3/anti-spoof-mn3.onnx', 'c4c99af04603b62d7e44f6f4daeb33e0daeccc696008c0b1d62f6f5cebbb3262'],
];
const dir = new URL('./models/', import.meta.url);
await mkdir(dir, { recursive: true });
const sha = (buf) => createHash('sha256').update(buf).digest('hex');
for (const [name, url, digest] of models) {
  const out = new URL(name, dir);
  const existing = await readFile(out).catch(() => null);
  if (existing && sha(existing) === digest) continue;
  const res = await fetch(url, { signal: AbortSignal.timeout(35_000), redirect: 'error' });
  if (!res.ok) throw Error(`Could not download ${name}: HTTP ${res.status}`);
  const data = Buffer.from(await res.arrayBuffer());
  if (data.length > 15_000_000 || sha(data) !== digest) throw Error(`Unexpected bytes for ${name}`);
  await writeFile(out, data);
}
