import { Router } from 'express';
import { uploadSignSchema, type UploadKind, type UploadSignature } from '@f2s/shared';
import { UPLOAD_ENDPOINT, cloudinary } from '../config/cloudinary';
import { env } from '../config/env';
import { asyncHandler, forbidden } from '../lib/errors';
import { PROFILE_PHOTO_REQUIRED_MESSAGE, profilePhotoRequired } from '../lib/profile-face-policy';
import { requireAuth } from '../middleware/auth';
import { uploadLimiter } from '../middleware/rateLimit';
import { validate } from '../middleware/validate';

export const uploadsRouter = Router();
uploadsRouter.use(requireAuth, uploadLimiter);

const IMAGE_FORMATS = 'jpg,jpeg,png,webp,heic';
const VOICE_FORMATS = 'webm,ogg,mp3,m4a,wav,mp4';

/**
 * Signed direct-to-Cloudinary uploads: the browser sends the file straight to Cloudinary, so our
 * servers never proxy media. The signature pins the folder, formats and incoming transformation,
 * so a client can't write outside its own folder or upload oversized originals.
 */
uploadsRouter.post(
  '/sign',
  validate(uploadSignSchema),
  asyncHandler(async (req, res) => {
    const user = req.user!;
    const { kind } = req.body as { kind: UploadKind };
    const timestamp = Math.round(Date.now() / 1000);

    let resource: 'image' | 'video' = 'image';
    const params: Record<string, string | number> = { timestamp };

    switch (kind) {
      case 'profile':
        params.folder = `f2s/profiles/${user._id}`;
        // An approved profile asset cannot be replaced behind the verdict.
        if (env.PROFILE_FACE_GATE_ENABLED || env.DISCOVER_SELFIE_ENABLED) params.overwrite = 'false';
        params.allowed_formats = IMAGE_FORMATS;
        params.transformation = 'c_limit,w_2400,h_2400';
        if (env.CLOUDINARY_MODERATION) params.moderation = env.CLOUDINARY_MODERATION;
        break;
      case 'selfie':
        params.folder = `f2s/selfies/${user._id}`;
        params.allowed_formats = IMAGE_FORMATS;
        params.transformation = 'c_limit,w_1600,h_1600';
        params.type = 'authenticated'; // private: only moderators see it, via signed URLs
        break;
      case 'chat_image':
      case 'chat_voice': {
        if (profilePhotoRequired(user)) throw forbidden(PROFILE_PHOTO_REQUIRED_MESSAGE, 'PROFILE_PHOTO_REQUIRED');
        if (!user.pairId) throw forbidden('You need a pair to share media', 'NOT_PAIRED');
        params.folder = `f2s/chat/${user.pairId}`;
        if (kind === 'chat_image') {
          params.allowed_formats = IMAGE_FORMATS;
          params.transformation = 'c_limit,w_1600,h_1600';
          if (env.CLOUDINARY_MODERATION) params.moderation = env.CLOUDINARY_MODERATION;
        } else {
          resource = 'video';
          params.allowed_formats = VOICE_FORMATS;
        }
        break;
      }
    }

    const signature = cloudinary.utils.api_sign_request(params, env.CLOUDINARY_API_SECRET);
    const body: UploadSignature = {
      uploadUrl: UPLOAD_ENDPOINT(resource),
      fields: { ...params, api_key: env.CLOUDINARY_API_KEY, signature },
    };
    res.json(body);
  }),
);
