import { randomBytes } from 'node:crypto';

// A short-lived, one-use in-memory reference. No persistence or raw photo caching.
const lifetime = 150_000;
type Entry = { id: string; photo: string; vector: Float32Array; expires: number; timer: NodeJS.Timeout };
export function createSelfieReferenceStore(clock = Date.now) {
  const pending = new Map<string, Entry>();
  function take(owner: string) {
    const result = pending.get(owner);
    if (result) { pending.delete(owner); clearTimeout(result.timer); }
    return result;
  }
  function discard(owner: string) { take(owner)?.vector.fill(0); }
  return {
    put(owner: string, photo: string, vector: Float32Array) {
      if (pending.size >= 128 && !pending.has(owner)) return;
      discard(owner);
      const id = randomBytes(18).toString('base64url');
      const timer = setTimeout(() => discard(owner), lifetime);
      timer.unref();
      pending.set(owner, { id, photo, vector, timer, expires: clock() + lifetime });
      return id;
    },
    has(owner: string, id: string, photo: string) {
      const entry = pending.get(owner);
      return entry?.id === id && entry.photo === photo && entry.expires > clock();
    },
    consume(owner: string, id: string, photo: string) {
      const entry = pending.get(owner);
      if (entry?.id !== id) return;
      take(owner);
      if (entry.photo === photo && entry.expires > clock()) return entry.vector;
      entry.vector.fill(0);
    },
  };
}
