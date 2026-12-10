import { env } from '../config/env';
import { logger } from '../config/logger';

const esc = (v: unknown) =>
  String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c] ?? c);
const safeUrl = (u: string) => (/^https?:\/\//i.test(u || '') ? esc(u) : '');

export interface SendEmailInput {
  to: string;
  subject: string;
  html: string;
  redactProviderBody?: boolean;
}

export async function sendEmail({ to, subject, html, redactProviderBody = false }: SendEmailInput): Promise<{ ok: boolean; simulated?: boolean; status?: number }> {
  const apiKey = env.BREVO_API_KEY;
  const fromEmail = env.FROM_EMAIL;
  const fromName = env.FROM_NAME || 'Pairzee';

  if (!fromEmail) {
    logger.warn('[Email] FROM_EMAIL is not configured');
    return { ok: false };
  }
  if (!apiKey) {
    logger.warn('[Email] BREVO_API_KEY is not configured');
    return { ok: false, simulated: true };
  }

  try {
    const res = await fetch('https://api.brevo.com/v3/smtp/email', {
      method: 'POST',
      signal: AbortSignal.timeout(15_000),
      headers: {
        accept: 'application/json',
        'api-key': apiKey,
        'content-type': 'application/json',
      },
      body: JSON.stringify({
        sender: { name: fromName, email: fromEmail },
        to: [{ email: to }],
        subject,
        htmlContent: html,
      }),
    });

    if (res.ok) {
      logger.info('E-mail accepted by Brevo');
      return { ok: true };
    }
    const body = redactProviderBody ? '' : await res.text().catch(() => '');
    logger.warn({ status: res.status, ...(body ? { body: body.slice(0, 200) } : {}) }, 'Brevo warning');
    return { ok: false, status: res.status };
  } catch (err) {
    logger.error({ err }, 'Brevo delivery error');
    return { ok: false };
  }
}

export function verifyEmailTemplate(name: string, verificationUrl: string, code: string) {
  return {
    subject: 'Verify Your Email — Pairzee',
    html: `<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <style>
    body { font-family: 'DM Sans', -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; background: #0c0e24; margin: 0; padding: 20px; color: #eef0ff; }
    .container { max-width: 580px; margin: 30px auto; background: #171a3d; border-radius: 24px; overflow: hidden; border: 1px solid rgba(160,170,255,0.18); box-shadow: 0 20px 50px rgba(0,0,0,0.4); }
    .header { background: linear-gradient(135deg, #4a4ee8, #8b46e8); padding: 36px 30px; text-align: center; color: white; }
    .header h1 { margin: 0; font-size: 28px; font-weight: 800; letter-spacing: -0.02em; }
    .header p { margin: 6px 0 0; font-size: 13px; opacity: 0.85; }
    .body { padding: 36px 30px; line-height: 1.6; }
    .body h2 { color: #8c90ff; margin-top: 0; font-size: 22px; }
    .code-box { background: #232852; border: 2px dashed #4a4ee8; border-radius: 14px; padding: 18px; text-align: center; margin: 24px 0; }
    .code { font-size: 34px; font-weight: 800; letter-spacing: 6px; color: #f5a700; font-family: monospace; }
    .btn { display: inline-block; background: linear-gradient(135deg, #4a4ee8, #8b46e8); color: white !important; padding: 14px 34px; border-radius: 99px; text-decoration: none; font-weight: bold; font-size: 16px; margin: 12px 0 20px; box-shadow: 0 8px 24px rgba(74,78,232,0.35); }
    .footer { background: #0c0e24; padding: 20px; text-align: center; color: #a3aad8; font-size: 13px; border-top: 1px solid rgba(160,170,255,0.12); }
  </style>
</head>
<body>
  <div class="container">
    <div class="header">
      <h1>Pairzee</h1>
      <p>Find your pair</p>
    </div>
    <div class="body">
      <h2>Welcome, ${esc(name)}!</h2>
      <p>Thanks for creating an account on <strong>Pairzee</strong>. Please verify your email to unlock your Pair Space.</p>
      <div class="code-box">
        <div style="font-size:13px;color:#a3aad8;margin-bottom:6px;text-transform:uppercase;letter-spacing:1px;">Your 6-Digit Verification Code</div>
        <div class="code">${esc(code)}</div>
      </div>
      ${
        safeUrl(verificationUrl)
          ? `<p style="text-align:center;margin-top:20px;">Or click the direct activation button below:</p>
      <div style="text-align:center;">
        <a href="${safeUrl(verificationUrl)}" class="btn">Verify My Email</a>
      </div>`
          : ''
      }
      <p style="color:#a3aad8;font-size:14px;margin-top:24px;">This code and link expire in <strong>24 hours</strong>. If you didn't create an account, you can safely ignore this email.</p>
    </div>
    <div class="footer">
      <p>© ${new Date().getFullYear()} Pairzee.</p>
    </div>
  </div>
</body>
</html>`,
  };
}

export function resetPasswordTemplate(name: string, resetUrl: string, minutes: number) {
  return {
    subject: 'Reset your Pairzee password',
    html: `<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <style>
    body { font-family: 'DM Sans', -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif; background: #0c0e24; margin: 0; padding: 20px; color: #eef0ff; }
    .container { max-width: 580px; margin: 30px auto; background: #171a3d; border-radius: 24px; overflow: hidden; border: 1px solid rgba(160,170,255,0.18); box-shadow: 0 20px 50px rgba(0,0,0,0.4); }
    .header { background: linear-gradient(135deg, #4a4ee8, #8b46e8); padding: 36px 30px; text-align: center; color: white; }
    .header h1 { margin: 0; font-size: 28px; font-weight: 800; letter-spacing: -0.02em; }
    .header p { margin: 6px 0 0; font-size: 13px; opacity: 0.85; }
    .body { padding: 36px 30px; line-height: 1.6; }
    .body h2 { color: #8c90ff; margin-top: 0; font-size: 22px; }
    .btn { display: inline-block; background: linear-gradient(135deg, #4a4ee8, #8b46e8); color: white !important; padding: 14px 34px; border-radius: 99px; text-decoration: none; font-weight: bold; font-size: 16px; margin: 12px 0 20px; box-shadow: 0 8px 24px rgba(74,78,232,0.35); }
    .link { word-break: break-all; color: #8c90ff; font-size: 12px; }
    .footer { background: #0c0e24; padding: 20px; text-align: center; color: #a3aad8; font-size: 13px; border-top: 1px solid rgba(160,170,255,0.12); }
  </style>
</head>
<body>
  <div class="container">
    <div class="header">
      <h1>Pairzee</h1>
      <p>Find your pair</p>
    </div>
    <div class="body">
      <h2>Reset your password</h2>
      <p>Hi ${esc(name)}, we got a request to set a new password for your Pairzee account.</p>
      ${
        safeUrl(resetUrl)
          ? `<div style="text-align:center;">
        <a href="${safeUrl(resetUrl)}" class="btn">Choose a new password</a>
      </div>
      <p class="link">${safeUrl(resetUrl)}</p>`
          : ''
      }
      <p style="color:#a3aad8;font-size:14px;margin-top:24px;">The link works once and expires in <strong>${esc(minutes)} minutes</strong>. Choosing a new password signs you out on every other device.</p>
      <p style="color:#a3aad8;font-size:14px;">Didn't ask for this? Ignore this email — your password stays exactly as it is.</p>
    </div>
    <div class="footer">
      <p>© ${new Date().getFullYear()} Pairzee.</p>
    </div>
  </div>
</body>
</html>`,
  };
}
