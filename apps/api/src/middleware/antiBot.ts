import type { NextFunction, Request, Response } from 'express';
import { env } from '../config/env';
import { logger } from '../config/logger';
import { badRequest, forbidden } from '../lib/errors';

const BOT_UA_RE = /\b(curl|wget|python-requests|python-urllib|scrapy|phantomjs|slimerjs|headlesschrome)\b/i;

/**
 * Lightweight anti-bot protection for public auth and pairing endpoints:
 * rejects filled honeypot fields, obvious scripted HTTP user-agents in production,
 * and verifies Cloudflare Turnstile tokens when `TURNSTILE_SECRET_KEY` is configured.
 */
export async function antiBotGuard(req: Request, _res: Response, next: NextFunction) {
  try {
    const body = (req.body ?? {}) as Record<string, unknown>;
    if (body.website || body.hp_field || body.confirm_email_alt) {
      return next(badRequest('Invalid submission', 'BOT_DETECTED'));
    }

    if (env.isProd) {
      const ua = (req.get('user-agent') ?? '').trim();
      if (!ua || BOT_UA_RE.test(ua)) {
        return next(forbidden('Automated requests are not permitted', 'BOT_BLOCKED'));
      }
    }

    if (env.TURNSTILE_SECRET_KEY) {
      const isMobile = req.get('x-client-platform') === 'mobile';
      const token =
        typeof body.captchaToken === 'string'
          ? body.captchaToken
          : typeof body['cf-turnstile-response'] === 'string'
            ? body['cf-turnstile-response']
            : '';

      if (!token && !isMobile) {
        return next(badRequest('Verification check required', 'CAPTCHA_REQUIRED'));
      }

      if (token) {
        const form = new URLSearchParams({
          secret: env.TURNSTILE_SECRET_KEY,
          response: token,
          remoteip: req.ip ?? '',
        });
        const verifyRes = await fetch('https://challenges.cloudflare.com/turnstile/v0/siteverify', {
          method: 'POST',
          body: form,
        });
        const data = (await verifyRes.json()) as { success?: boolean };
        if (!data.success) {
          logger.warn({ ip: req.ip }, 'Turnstile anti-bot check failed');
          return next(forbidden('Bot verification failed', 'CAPTCHA_FAILED'));
        }
      }
    }

    next();
  } catch (err) {
    next(err);
  }
}

