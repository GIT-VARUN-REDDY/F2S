import { MIN_AGE } from './constants.js';

/** Whole years between `dob` and `now`, using UTC calendar fields. */
export function ageFromDob(dob: Date | string, now: Date = new Date()): number {
  const d = typeof dob === 'string' ? new Date(dob) : dob;
  let age = now.getUTCFullYear() - d.getUTCFullYear();
  const m = now.getUTCMonth() - d.getUTCMonth();
  if (m < 0 || (m === 0 && now.getUTCDate() < d.getUTCDate())) age -= 1;
  return age;
}

export function isAdultDob(dob: Date | string, now: Date = new Date()): boolean {
  const d = typeof dob === 'string' ? new Date(dob) : dob;
  if (Number.isNaN(d.getTime())) return false;
  return ageFromDob(d, now) >= MIN_AGE;
}

/**
 * Inclusive date-of-birth bounds for people whose age is within [minAge, maxAge] today.
 * Query shape: `dob: { $gte: gte, $lte: lte }`.
 */
export function dobBoundsForAges(minAge: number, maxAge: number, now: Date = new Date()) {
  const y = now.getUTCFullYear();
  const mo = now.getUTCMonth();
  const day = now.getUTCDate();
  const lte = new Date(Date.UTC(y - minAge, mo, day, 23, 59, 59, 999));
  const gte = new Date(Date.UTC(y - maxAge - 1, mo, day + 1, 0, 0, 0, 0));
  return { gte, lte };
}

/** Great-circle distance in km. Points are [lng, lat]. */
export function haversineKm(a: [number, number], b: [number, number]): number {
  const R = 6371;
  const toRad = (x: number) => (x * Math.PI) / 180;
  const dLat = toRad(b[1] - a[1]);
  const dLng = toRad(b[0] - a[0]);
  const s =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(a[1])) * Math.cos(toRad(b[1])) * Math.sin(dLng / 2) ** 2;
  return 2 * R * Math.asin(Math.min(1, Math.sqrt(s)));
}

export interface CompatInput {
  interests: readonly string[];
  dob: Date | string | null | undefined;
  coords?: [number, number] | null;
}

export function sharedInterests(a: readonly string[], b: readonly string[]): string[] {
  const set = new Set(b);
  return a.filter((x) => set.has(x));
}

/**
 * 0–100 compatibility. Interests dominate (70), then age closeness (15), then proximity (15).
 * Missing location contributes a neutral half-score so it neither helps nor hurts.
 */
export function compatibilityScore(a: CompatInput, b: CompatInput, now: Date = new Date()): number {
  const shared = sharedInterests(a.interests, b.interests).length;
  const denom = Math.max(1, Math.min(a.interests.length, b.interests.length));
  const interestPart = Math.min(1, shared / denom);

  let agePart = 0.5;
  if (a.dob && b.dob) {
    const gap = Math.abs(ageFromDob(a.dob, now) - ageFromDob(b.dob, now));
    agePart = Math.max(0, 1 - gap / 15);
  }

  let distPart = 0.5;
  if (a.coords && b.coords) {
    const km = haversineKm(a.coords, b.coords);
    distPart = Math.exp(-km / 120);
  }

  return Math.round(100 * (0.7 * interestPart + 0.15 * agePart + 0.15 * distPart));
}

/** Extracts an 11-char YouTube video id from a URL or bare id. */
export function parseYouTubeId(input: string): string | null {
  const raw = input.trim();
  if (/^[\w-]{11}$/.test(raw)) return raw;
  try {
    // people paste "youtu.be/…" and "www.youtube.com/watch?v=…" without the scheme
    const u = new URL(/^[a-z][a-z0-9+.-]*:\/\//i.test(raw) ? raw : `https://${raw}`);
    if (u.protocol !== 'https:' && u.protocol !== 'http:') return null;
    const host = u.hostname.replace(/^www\./, '').replace(/^m\./, '');
    if (host === 'youtu.be') {
      const id = u.pathname.slice(1).split('/')[0] ?? '';
      return /^[\w-]{11}$/.test(id) ? id : null;
    }
    if (host === 'youtube.com' || host === 'music.youtube.com' || host === 'youtube-nocookie.com') {
      const v = u.searchParams.get('v');
      if (v && /^[\w-]{11}$/.test(v)) return v;
      const m = u.pathname.match(/^\/(?:embed|shorts|live|v)\/([\w-]{11})/);
      if (m?.[1]) return m[1];
    }
  } catch {
    /* not a URL */
  }
  return null;
}

/** FNV-1a 32-bit hash. Stable, tiny, good enough for deterministic daily picks. */
export function hash32(input: string): number {
  let h = 0x811c9dc5;
  for (let i = 0; i < input.length; i++) {
    h ^= input.charCodeAt(i);
    h = Math.imul(h, 0x01000193);
  }
  return h >>> 0;
}

export function clamp(n: number, lo: number, hi: number): number {
  return Math.min(hi, Math.max(lo, n));
}
