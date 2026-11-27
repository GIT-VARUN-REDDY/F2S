/**
 * Tiny token-bucket limiter keyed by an arbitrary string (a socket id, usually).
 * `perSecond` tokens refill continuously up to `burst`.
 */
export function createLimiter(perSecond: number, burst: number) {
  const buckets = new Map<string, { tokens: number; at: number }>();
  return {
    take(key: string, now = Date.now()): boolean {
      const b = buckets.get(key) ?? { tokens: burst, at: now };
      b.tokens = Math.min(burst, b.tokens + ((now - b.at) / 1000) * perSecond);
      b.at = now;
      if (b.tokens < 1) {
        buckets.set(key, b);
        return false;
      }
      b.tokens -= 1;
      buckets.set(key, b);
      return true;
    },
    drop(key: string) {
      buckets.delete(key);
    },
    get size() {
      return buckets.size;
    },
  };
}
