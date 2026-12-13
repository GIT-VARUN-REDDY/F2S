import { randomBytes, randomInt } from 'node:crypto';

const validMs = 120_000;
const maximumPending = 250;
type Challenge = { id: string; publicId: string; direction: -1 | 1; digest: string; expires: number; reference?: string };

export function createChallengeStore(clock = Date.now) {
  const pending = new Map<string, Challenge & { timer: NodeJS.Timeout }>();
  const remove = (key: string) => {
    const previous = pending.get(key);
    if (previous) clearTimeout(previous.timer);
    pending.delete(key);
  };
  return {
    issue(owner: string, publicId: string, digest: string, reference?: string) {
      const now = clock();
      for (const [key, value] of pending) if (value.expires <= now) remove(key);
      if (pending.size >= maximumPending && !pending.has(owner)) return;
      const value: Challenge = { id: randomBytes(18).toString('base64url'), publicId,
        direction: randomInt(2) === 0 ? -1 : 1, digest, reference, expires: now + validMs };
      remove(owner);
      const timer = setTimeout(() => remove(owner), validMs);
      timer.unref();
      pending.set(owner, { ...value, timer });
      return value;
    },
    consume(owner: string, id: string, publicId: string) {
      const value = pending.get(owner);
      if (!value || value.id !== id) return;
      remove(owner);
      return value.expires > clock() && value.publicId === publicId ? value : undefined;
    },
  };
}

export const maxSelfieJpeg = 360_000;
export function splitCaptures(bytes: Buffer): readonly [Buffer, Buffer] | undefined {
  if (bytes.length < 12 || bytes.length > 4 + maxSelfieJpeg * 2) return;
  const offset = bytes.readUInt32BE() + 4;
  if (offset < 8 || offset > 4 + maxSelfieJpeg || offset > bytes.length - 4 || bytes.length - offset > maxSelfieJpeg) return;
  const a = bytes.subarray(4, offset), b = bytes.subarray(offset);
  const jpeg = (x: Buffer) => x[0] === 255 && x[1] === 216 && x.at(-2) === 255 && x.at(-1) === 217;
  if (!jpeg(a) || !jpeg(b) || a.equals(b)) return;
  return [a, b];
}
