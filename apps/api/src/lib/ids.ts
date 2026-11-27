import { randomBytes, createHash } from 'node:crypto';
import { Types } from 'mongoose';

export const isObjectId = (v: unknown): v is string => typeof v === 'string' && /^[a-f\d]{24}$/i.test(v);
export const oid = (v: string | Types.ObjectId) => new Types.ObjectId(v);
export const sameId = (a: unknown, b: unknown) => a != null && b != null && String(a) === String(b);

/** 8-char, URL-safe, unambiguous invite code. */
export function newInviteCode(): string {
  const alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  const bytes = randomBytes(8);
  let out = '';
  for (let i = 0; i < 8; i++) out += alphabet[bytes[i]! % alphabet.length];
  return out;
}

export const randomToken = (bytes = 48) => randomBytes(bytes).toString('base64url');
export const sha256 = (s: string) => createHash('sha256').update(s).digest('hex');
