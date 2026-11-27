export interface Cursor {
  /** Epoch ms of the sort key (lastActiveAt). */
  t: number;
  id: string;
}

export function encodeCursor(t: Date | number, id: string): string {
  return Buffer.from(`${Number(t)}:${id}`).toString('base64url');
}

/** Returns null for anything that isn't a cursor we issued — callers then start from the top. */
export function decodeCursor(raw?: string | null): Cursor | null {
  if (!raw) return null;
  try {
    const [t, id] = Buffer.from(raw, 'base64url').toString('utf8').split(':');
    if (!t || !id || !/^\d{1,16}$/.test(t) || !/^[a-f\d]{24}$/i.test(id)) return null;
    return { t: Number(t), id };
  } catch {
    return null;
  }
}
