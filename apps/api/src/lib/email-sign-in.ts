import { createHmac, randomInt } from 'node:crypto';
import { model, Schema } from 'mongoose';
import { env } from '../config/env';
import { AppError, badRequest } from './errors';
import { sendEmail } from './email';

const CODE_TTL = 10 * 60_000;
const MIN_SEND_GAP = 60_000;
const MAX_ATTEMPTS = 5;

interface Challenge {
  _id: string;
  codeHash: string;
  nextSendAt: Date;
  expiresAt: Date;
  attempts: number;
  used: boolean;
}

const schema = new Schema<Challenge>({
  _id: { type: String, required: true },
  codeHash: { type: String, required: true },
  nextSendAt: { type: Date, required: true },
  expiresAt: { type: Date, required: true, expires: 0 },
  attempts: { type: Number, required: true },
  used: { type: Boolean, required: true },
}, { versionKey: false });
export const EmailSignInChallenge = model('EmailSignInChallenge', schema);

const hmac = (label: string, value: string) =>
  createHmac('sha256', env.JWT_ACCESS_SECRET).update(label).update('\0').update(value).digest('hex');
const emailKey = (email: string) => hmac('email-sign-in:address', email);
const codeHash = (key: string, code: string) => hmac('email-sign-in:code', key + ':' + code);
const duplicateKey = (error: unknown) =>
  !!error && typeof error === 'object' && 'code' in error && error.code === 11000;

export function requireEmailSignIn() {
  if (!env.emailEnabled) {
    throw new AppError(503, 'EMAIL_LOGIN_UNAVAILABLE', 'Email sign-in is unavailable. Try Google or come back later.');
  }
}

export async function sendEmailSignInCode(email: string) {
  requireEmailSignIn();
  const key = emailKey(email);
  const code = String(randomInt(1_000_000)).padStart(6, '0');
  const hash = codeHash(key, code);
  const now = new Date();
  const next = {
    codeHash: hash,
    nextSendAt: new Date(+now + MIN_SEND_GAP),
    expiresAt: new Date(+now + CODE_TTL),
    attempts: 0,
    used: false,
  };
  // A unique _id makes the cooldown atomic across API instances. Avoid user lookup:
  // requesting a code follows the same path for existing and new accounts.
  try {
    await EmailSignInChallenge.updateOne({
      _id: key, nextSendAt: { $lte: now },
    }, { $set: next }, { upsert: true });
  } catch (error) {
    if (duplicateKey(error)) return; // Already sent recently; same response shape.
    throw error;
  }

  const delivery = await sendEmail({
    to: email,
    subject: 'Your Pairzee sign-in code',
    html: '<p>Your Pairzee sign-in code:</p><p style="font-size:28px;font-weight:bold">' +
      code + '</p><p>Enter this code in Pairzee within 10 minutes. If you did not request it, ignore this email. Never share the code.</p>',
    redactProviderBody: true,
  });
  if (delivery.ok) return;
  await EmailSignInChallenge.updateOne({ _id: key, codeHash: hash }, {
    $set: { used: true, codeHash: '' },
  });
  throw new AppError(503, 'EMAIL_CODE_NOT_SENT', 'Could not send a code right now. Wait a minute and try again.');
}

export async function consumeEmailSignInCode(email: string, code: string) {
  requireEmailSignIn();
  const key = emailKey(email);
  const hash = codeHash(key, code);
  const active = { _id: key, used: false, expiresAt: { $gt: new Date() }, attempts: { $lt: MAX_ATTEMPTS } };
  const used = await EmailSignInChallenge.findOneAndUpdate(
    { ...active, codeHash: hash },
    { $set: { used: true, codeHash: '' } },
    { projection: { _id: 1 } },
  ).lean();
  if (used) return;
  await EmailSignInChallenge.updateOne({ ...active, codeHash: { $ne: hash } }, { $inc: { attempts: 1 } });
  throw badRequest('That code is invalid or expired. Try again or request a new code.', 'INVALID_SIGN_IN_CODE');
}
