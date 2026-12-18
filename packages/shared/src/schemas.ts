import { z } from 'zod';
import {
  BIO_MAX,
  GAME_TYPES,
  GENDERS,
  INTEREST_IDS,
  MAX_AGE,
  MAX_INTERESTS,
  MAX_PHOTOS,
  MESSAGE_MAX,
  MIN_AGE,
  MIN_INTERESTS,
  MIN_PHOTOS,
  MOOD_IDS,
  NAME_MAX,
  NAME_MIN,
  REPORT_REASON_IDS,
  REQUEST_NOTE_MAX,
  UPLOAD_KINDS,
} from './constants.js';
import { isAdultDob } from './utils.js';

export const idSchema = z.string().regex(/^[a-f\d]{24}$/i, 'Invalid id');

export const emailSchema = z.string().trim().toLowerCase().email('Enter a valid email').max(254);
export const passwordSchema = z
  .string()
  .min(8, 'Use at least 8 characters')
  .max(128, 'Use at most 128 characters');
export const nameSchema = z
  .string()
  .trim()
  .min(NAME_MIN, `Use at least ${NAME_MIN} characters`)
  .max(NAME_MAX)
  .regex(/^[\p{L}\p{M}][\p{L}\p{M}\s.'’-]*$/u, 'Letters only, please');

export const registerSchema = z.object({
  email: emailSchema,
  password: passwordSchema,
  name: nameSchema,
  ref: z.string().trim().max(32).optional(),
});
export type RegisterInput = z.infer<typeof registerSchema>;

export const loginSchema = z.object({
  email: emailSchema,
  password: z.string().min(1).max(128),
});
export type LoginInput = z.infer<typeof loginSchema>;

export const verifyEmailSchema = z
  .object({
    email: emailSchema.optional(),
    code: z.string().trim().regex(/^\d{6}$/, 'Enter the 6-digit code').optional(),
    token: z.string().trim().regex(/^[a-f0-9]{64}$/).optional(),
  })
  .refine((v) => Boolean(v.token || (v.email && v.code)), 'Provide a verification token or email and 6-digit code');
export type VerifyEmailInput = z.infer<typeof verifyEmailSchema>;

export const resendVerificationSchema = z.object({
  email: emailSchema,
});

export const forgotPasswordSchema = z.object({
  email: emailSchema,
});
export type ForgotPasswordInput = z.infer<typeof forgotPasswordSchema>;

export const resetPasswordSchema = z.object({
  token: z.string().trim().regex(/^[a-f0-9]{64}$/, 'This reset link is not valid'),
  password: passwordSchema,
});
export type ResetPasswordInput = z.infer<typeof resetPasswordSchema>;

export const googleSchema = z
  .object({
    /** ID token from Google Identity Services, or an access token from the redirect flow. */
    credential: z.string().min(20).max(4096).optional(),
    /** Authorization code from the redirect flow, exchanged server-side. */
    code: z.string().min(8).max(4096).optional(),
    redirect_uri: z
      .string()
      .max(512)
      .regex(/^https?:\/\/[^\s]+$/, 'Use an http(s) redirect URI')
      .optional(),
    ref: z.string().trim().max(32).optional(),
  })
  .refine((v) => Boolean(v.credential || v.code), {
    message: 'Send a Google credential or authorization code',
    path: ['credential'],
  });

export const deleteAccountSchema = z.object({
  password: z.string().max(128).optional(),
  confirm: z.literal('DELETE'),
});

const isoDate = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/, 'Use YYYY-MM-DD')
  .refine((s) => !Number.isNaN(new Date(s).getTime()), 'Invalid date')
  .refine((s) => isAdultDob(s), `You must be at least ${MIN_AGE}`)
  .refine((s) => new Date(s).getUTCFullYear() >= new Date().getUTCFullYear() - 100, 'Invalid date');

export const photoInputSchema = z.object({
  publicId: z.string().min(3).max(200),
  width: z.number().int().positive().max(30000),
  height: z.number().int().positive().max(30000),
});
export type PhotoInput = z.infer<typeof photoInputSchema>;

export const profileUpdateSchema = z.object({
  name: nameSchema,
  dob: isoDate,
  gender: z.enum(GENDERS),
  lookingFor: z.array(z.enum(GENDERS)).min(1, 'Pick at least one').max(GENDERS.length),
  interests: z
    .array(z.enum(INTEREST_IDS))
    .min(MIN_INTERESTS, `Pick at least ${MIN_INTERESTS}`)
    .max(MAX_INTERESTS, `Pick at most ${MAX_INTERESTS}`),
  bio: z.string().trim().max(BIO_MAX).default(''),
  city: z.string().trim().max(80).default(''),
  photos: z.array(photoInputSchema).min(MIN_PHOTOS, 'Add at least one photo').max(MAX_PHOTOS),
  location: z.object({ lng: z.number().min(-180).max(180), lat: z.number().min(-90).max(90) }).nullable().optional(),
  discoverable: z.boolean().optional(),
});
export type ProfileUpdateInput = z.infer<typeof profileUpdateSchema>;

export const settingsSchema = z.object({ dnd: z.boolean() }).partial();
export const moodSchema = z.object({ mood: z.enum(MOOD_IDS).nullable() });

const csv = <T extends z.ZodTypeAny>(item: T) =>
  z.preprocess(
    (v) => (typeof v === 'string' ? (v === '' ? [] : v.split(',')) : v),
    z.array(item).max(MAX_INTERESTS * 2),
  );
const flag = z.preprocess((v) => v === true || v === 'true' || v === '1', z.boolean());

export const discoverQuerySchema = z
  .object({
    gender: csv(z.enum(GENDERS)).optional(),
    interests: csv(z.enum(INTEREST_IDS)).optional(),
    ageMin: z.coerce.number().int().min(MIN_AGE).max(MAX_AGE).default(MIN_AGE),
    ageMax: z.coerce.number().int().min(MIN_AGE).max(MAX_AGE).default(MAX_AGE),
    distance: z.coerce.number().int().min(1).max(20000).optional(),
    online: flag.default(false),
    verified: flag.default(false),
    cursor: z.string().max(120).optional(),
    limit: z.coerce.number().int().min(1).max(30).default(12),
  })
  .refine((q) => q.ageMin <= q.ageMax, { message: 'ageMin must be ≤ ageMax', path: ['ageMin'] });
export type DiscoverQuery = z.infer<typeof discoverQuerySchema>;

export const swipeSchema = z.object({
  userId: idSchema,
  action: z.enum(['skip', 'wave', 'heart']),
});

export const pairRequestSchema = z.object({
  to: idSchema,
  message: z.string().trim().max(REQUEST_NOTE_MAX).optional(),
  mutualLikeOnly: z.boolean().optional(),
});

export const reportSchema = z.object({
  userId: idSchema,
  reason: z.enum(REPORT_REASON_IDS),
  details: z.string().trim().max(500).optional(),
});

export const blockSchema = z.object({ userId: idSchema });

export const uploadSignSchema = z.object({ kind: z.enum(UPLOAD_KINDS) });

const replyRefSchema = z
  .object({
    id: z.string().min(1).max(80),
    senderId: z.string().max(80).nullable(),
    kind: z.enum(['text', 'image', 'voice', 'sticker', 'gif', 'game_invite', 'system']),
    text: z.string().max(200),
  })
  .nullable()
  .optional();

export const chatSendSchema = z.discriminatedUnion('kind', [
  z.object({
    kind: z.literal('text'),
    text: z.string().trim().min(1).max(MESSAGE_MAX),
    clientId: z.string().max(64).optional(),
    replyTo: replyRefSchema,
  }),
  z.object({
    kind: z.literal('sticker'),
    text: z.string().trim().min(1).max(64),
    clientId: z.string().max(64).optional(),
    replyTo: replyRefSchema,
  }),
  z.object({
    kind: z.literal('gif'),
    text: z.string().trim().url().max(500),
    clientId: z.string().max(64).optional(),
    replyTo: replyRefSchema,
  }),
  z.object({
    kind: z.literal('image'),
    media: z.object({
      publicId: z.string().min(3).max(200),
      width: z.number().int().positive().max(30000),
      height: z.number().int().positive().max(30000),
    }),
    clientId: z.string().max(64).optional(),
    replyTo: replyRefSchema,
  }),
  z.object({
    kind: z.literal('voice'),
    media: z.object({ publicId: z.string().min(3).max(200), duration: z.number().min(0.3).max(300) }),
    clientId: z.string().max(64).optional(),
    replyTo: replyRefSchema,
  }),
]);

// Accept one bounded emoji, including a flag, keycap, skin tone, or joined glyph.
const sparkUnit = String.raw`(?:\p{Emoji_Modifier_Base}\uFE0F?\p{Emoji_Modifier}|\p{Extended_Pictographic}\uFE0F?)`;
const sparkPattern = new RegExp(
  String.raw`^(?:${sparkUnit}(?:\u200D${sparkUnit}){0,7}|\p{Regional_Indicator}{2}|[#*0-9]\uFE0F?\u20E3|\u{1F3F4}[\u{E0061}-\u{E007A}]{2,7}\u{E007F})$`,
  'u',
);
export const emojiSchema = z.object({
  emoji: z.string().max(32).refine((value) => value === value.trim() && sparkPattern.test(value), {
    message: 'Use one emoji',
  }),
});
export const gameInviteSchema = z.object({ game: z.enum(GAME_TYPES) });

export const strokeSchema = z.object({
  id: z.string().min(1).max(40),
  color: z.string().regex(/^#[0-9a-fA-F]{6}$/),
  size: z.number().min(1).max(40),
  points: z.array(z.tuple([z.number().min(0).max(1), z.number().min(0).max(1)])).min(1).max(200),
  kind: z.enum(['stroke', 'fill']).optional(),
  brush: z.enum(['pen', 'marker', 'neon', 'eraser']).optional(),
  done: z.boolean().optional(),
});

export const pushSubscriptionSchema = z.object({
  endpoint: z.string().url().max(1000),
  keys: z.object({ p256dh: z.string().max(200), auth: z.string().max(100) }),
});

export const fcmTokenSchema = z.object({
  token: z.string().trim().min(20).max(4096),
  platform: z.enum(['android', 'ios']).default('android'),
});

export const verificationSubmitSchema = z.object({
  publicId: z.string().min(3).max(200),
});
