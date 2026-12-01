import { useEffect, useState, type FormEvent } from 'react';
import { forgotPasswordSchema, loginSchema, registerSchema } from '@f2s/shared';
import { ApiError, googleClientId } from '../lib/api';
import { Link, navigate, useSearchParams } from '../lib/router';
import { useSeo } from '../lib/seo';
import { useAuth } from '../state/auth';
import { Button, Field, IconButton } from '../ui/kit';
import { Icon, type IconName } from '../ui/icons';

type Mode = 'signin' | 'signup';
type Errors = Partial<Record<'name' | 'email' | 'password' | 'code', string>>;

const googleRedirectUri = () => `${window.location.origin}/auth`;

/** Full-page Google OAuth: the server swaps the returned code using the client secret, which never reaches the browser. */
function googleAuthorizeUrl(clientId: string): string {
  const query = new URLSearchParams({
    client_id: clientId,
    redirect_uri: googleRedirectUri(),
    response_type: 'code',
    scope: 'openid email profile',
    prompt: 'select_account',
  });
  return `https://accounts.google.com/o/oauth2/v2/auth?${query.toString()}`;
}

function GoogleGlyph() {
  return (
    <svg width="18" height="18" viewBox="0 0 48 48" aria-hidden="true" focusable="false">
      <path fill="#EA4335" d="M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z" />
      <path fill="#4285F4" d="M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z" />
      <path fill="#FBBC05" d="M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z" />
      <path fill="#34A853" d="M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z" />
    </svg>
  );
}

/** Only same-site paths: never let `?next=` bounce someone to another origin. */
function safeNext(raw: string | null): string | null {
  return raw && raw.startsWith('/') && !raw.startsWith('//') && !raw.startsWith('/\\') ? raw : null;
}

const POINTS: Array<{ icon: IconName; text: string }> = [
  { icon: 'compass', text: 'Meet real people who finished their profiles.' },
  { icon: 'link', text: 'Pair up and unlock a private space for two.' },
  { icon: 'gamepad', text: 'Play, browse, draw, watch, chat and call together.' },
];

export default function Auth({ mode }: { mode: Mode }) {
  const { login, register, verifyEmail, resendVerification, forgotPassword, google } = useAuth();
  const params = useSearchParams();
  const next = safeNext(params.get('next'));
  const signup = mode === 'signup';

  useSeo(
    signup
      ? { title: 'Create your account', description: 'Join Pairzee, meet your pair, and unlock a private space for games, a shared browser, chat and calls.', path: '/signup' }
      : { title: 'Sign in', description: 'Sign in to Pairzee to find your pair.', path: '/signin', noindex: true },
  );

  const [values, setValues] = useState({ name: '', email: '', password: '', code: '' });
  const [verifyMode, setVerifyMode] = useState(false);
  const [forgotMode, setForgotMode] = useState(false);
  const [errors, setErrors] = useState<Errors>({});
  const [formError, setFormError] = useState<string | null>(null);
  const [formInfo, setFormInfo] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [reveal, setReveal] = useState(false);
  const [googleId, setGoogleId] = useState<string | null>(null);

  const set = (k: keyof typeof values) => (e: { target: { value: string } }) => {
    setValues((v) => ({ ...v, [k]: e.target.value }));
    if (errors[k]) setErrors((x) => ({ ...x, [k]: undefined }));
  };

  const land = (onboarded: boolean) => navigate(onboarded ? (next ?? '/') : '/onboarding', { replace: true });

  useEffect(() => {
    /* The Google redirect fallback comes back here: ?code=… for the server exchange, or #access_token=… */
    const hash = new URLSearchParams(window.location.hash.replace(/^#/, ''));
    const googleToken = hash.get('id_token') ?? hash.get('access_token');
    const googleCode = params.get('code');
    const googleError = params.get('error') ?? hash.get('error');

    if (googleToken || googleCode || googleError) {
      const clean = new URLSearchParams(window.location.search);
      for (const key of ['code', 'scope', 'state', 'error', 'error_description', 'authuser', 'hd', 'session_state', 'prompt']) {
        clean.delete(key);
      }
      const qs = clean.toString();
      window.history.replaceState(null, '', window.location.pathname + (qs ? `?${qs}` : ''));
    }

    if (googleError) {
      setFormError(googleError === 'access_denied' ? 'Google sign-in was cancelled.' : 'Google sign-in failed. Please try again.');
      return;
    }

    if (googleToken || googleCode) {
      setBusy(true);
      setFormError(null);
      setFormInfo('Finishing sign-in with Google…');
      google({ credential: googleToken ?? undefined, code: googleCode ?? undefined, redirect_uri: googleRedirectUri() })
        .then((u) => land(u.onboarded))
        .catch((err: unknown) => {
          setFormInfo(null);
          setFormError(err instanceof ApiError ? err.message : 'Google sign-in failed. Please try again.');
        })
        .finally(() => setBusy(false));
      return;
    }

    const token = params.get('token');
    const emailParam = params.get('email');
    if (emailParam) setValues((v) => ({ ...v, email: emailParam }));
    if (!token) return;
    setVerifyMode(true);
    setBusy(true);
    setFormError(null);
    setFormInfo('Verifying your email…');
    verifyEmail({ token, email: emailParam ?? undefined })
      .then((u) => land(u.onboarded))
      .catch((err: unknown) => {
        setFormInfo(null);
        setFormError(err instanceof ApiError ? err.message : 'This link has expired. Please request a new code.');
      })
      .finally(() => setBusy(false));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (busy) return;
    setFormError(null);
    setFormInfo(null);

    if (forgotMode) {
      await handleForgot();
      return;
    }

    if (verifyMode) {
      const cleanCode = values.code.trim();
      if (!/^\d{6}$/.test(cleanCode)) {
        setErrors({ code: 'Enter the 6-digit code sent to your email.' });
        return;
      }
      setErrors({});
      setBusy(true);
      try {
        const u = await verifyEmail({ email: values.email.trim().toLowerCase(), code: cleanCode });
        land(u.onboarded);
      } catch (err) {
        setFormError(err instanceof ApiError ? err.message : 'Verification failed. Please try again.');
      } finally {
        setBusy(false);
      }
      return;
    }

    const parsed = signup ? registerSchema.safeParse(values) : loginSchema.safeParse({ email: values.email, password: values.password });
    if (!parsed.success) {
      const fieldErrors: Errors = {};
      for (const issue of parsed.error.issues) {
        const key = issue.path[0] as keyof Errors;
        if (key && !fieldErrors[key]) fieldErrors[key] = issue.message;
      }
      setErrors(fieldErrors);
      return;
    }
    setErrors({});
    setBusy(true);
    try {
      if (signup) {
        const res = await register(parsed.data as Parameters<typeof register>[0]);
        if (res.requiresVerification) {
          setVerifyMode(true);
          setValues((v) => ({ ...v, email: res.email ?? v.email, code: '' }));
          setFormInfo(res.message ?? `Verification code sent to ${values.email}. Please check your inbox.`);
        } else if (res.user) {
          land(res.user.onboarded);
        }
      } else {
        const u = await login(parsed.data as Parameters<typeof login>[0]);
        land(u.onboarded);
      }
    } catch (err) {
      if (err instanceof ApiError && err.code === 'EMAIL_UNVERIFIED') {
        setVerifyMode(true);
        setValues((v) => ({ ...v, code: '' }));
        setFormInfo(err.message);
      } else {
        setFormError(err instanceof ApiError ? err.message : 'Something went wrong. Please try again.');
      }
    } finally {
      setBusy(false);
    }
  };

  const handleResend = async () => {
    const email = values.email.trim().toLowerCase();
    if (!email) {
      setFormError('Enter your email to resend the verification code.');
      return;
    }
    setBusy(true);
    setFormError(null);
    setFormInfo(null);
    try {
      const res = await resendVerification(email);
      setValues((v) => ({ ...v, code: '' }));
      setFormInfo(res.message);
    } catch (err) {
      setFormError(err instanceof ApiError ? err.message : 'Failed to resend verification code.');
    } finally {
      setBusy(false);
    }
  };

  /* Declared, not assigned, so `submit` above can call it before this line runs. */
  async function handleForgot() {
    const parsed = forgotPasswordSchema.safeParse({ email: values.email.trim().toLowerCase() });
    if (!parsed.success) {
      setErrors({ email: parsed.error.issues[0]?.message ?? 'Enter the email you signed up with.' });
      return;
    }
    setErrors({});
    setBusy(true);
    try {
      const res = await forgotPassword(parsed.data.email);
      setForgotMode(false);
      setValues((v) => ({ ...v, password: '' }));
      setFormInfo(res.message);
    } catch (err) {
      setFormError(err instanceof ApiError ? err.message : 'Could not send the reset link. Please try again.');
    } finally {
      setBusy(false);
    }
  }

  /* The client id is public, so the API can hand it over when the web build has no VITE var. */
  useEffect(() => {
    let cancelled = false;
    googleClientId().then((id) => {
      if (!cancelled) setGoogleId(id);
    });
    return () => {
      cancelled = true;
    };
  }, []);

  const startGoogle = () => {
    if (!googleId || busy) return;
    setBusy(true);
    setFormError(null);
    setFormInfo('Taking you to Google…');
    window.location.assign(googleAuthorizeUrl(googleId));
  };

  const switchMode = () => navigate(`${signup ? '/signin' : '/signup'}${next ? `?next=${encodeURIComponent(next)}` : ''}`, { replace: true });

  return (
    <div className="auth">
      <div className="auth__aside">
        <h1>{signup ? 'Your pair starts here.' : 'Good to see you again.'}</h1>
        <p>{signup ? 'Create your account, finish your profile, and start meeting people who are ready to pair.' : 'Sign in to check your requests, your pair and your Pair Space.'}</p>
        <ul className="auth__points">
          {POINTS.map((p) => (
            <li key={p.text}>
              <span className="fitem__icon" aria-hidden>
                <Icon name={p.icon} />
              </span>
              {p.text}
            </li>
          ))}
        </ul>
      </div>

      <section className="auth__card glass glass--xl" aria-labelledby="auth-title">
        <h2 id="auth-title">{forgotMode ? 'Reset your password' : verifyMode ? 'Verify your email' : signup ? 'Create your account' : 'Sign in'}</h2>
        <p className="auth__sub">
          {forgotMode
            ? 'We’ll email you a one-time link to set a new password.'
            : verifyMode
              ? `Enter the 6-digit code sent to ${values.email || 'your email'}.`
              : signup
                ? 'It takes about two minutes.'
                : 'Welcome back to Pairzee.'}
        </p>

        <form className="auth__form" onSubmit={submit} noValidate>
          {formError ? (
            <div className="auth__error" role="alert">
              {formError}
            </div>
          ) : null}
          {formInfo ? (
            <div className="auth__info" role="status" style={{ padding: '10px 14px', borderRadius: 12, background: 'rgba(116, 143, 252, 0.14)', border: '1px solid rgba(116, 143, 252, 0.35)', fontSize: '0.9rem' }}>
              {formInfo}
            </div>
          ) : null}

          {forgotMode ? (
            <>
              <Field label="Email" htmlFor="forgot-email" error={errors.email}>
                <input
                  id="forgot-email"
                  className="input"
                  type="email"
                  autoComplete="email"
                  placeholder="you@example.com"
                  value={values.email}
                  onChange={set('email')}
                  aria-invalid={!!errors.email}
                  required
                />
              </Field>
              <Button type="submit" variant="primary" size="lg" block loading={busy}>
                Send reset link
              </Button>
              <div style={{ display: 'flex', justifyContent: 'center', marginTop: 4 }}>
                <button
                  type="button"
                  className="link"
                  onClick={() => {
                    setForgotMode(false);
                    setErrors({});
                    setFormError(null);
                    setFormInfo(null);
                  }}
                  disabled={busy}
                  style={{ background: 'none', border: 0, color: 'var(--tide)', cursor: 'pointer', padding: 0 }}
                >
                  Back to sign in
                </button>
              </div>
            </>
          ) : verifyMode ? (
            <>
              <Field label="6-digit verification code" htmlFor="code" error={errors.code}>
                <input
                  id="code"
                  className="input"
                  inputMode="numeric"
                  autoComplete="one-time-code"
                  maxLength={6}
                  placeholder="123456"
                  value={values.code}
                  onChange={set('code')}
                  aria-invalid={!!errors.code}
                  required
                />
              </Field>
              <Button type="submit" variant="primary" size="lg" block loading={busy}>
                Verify email
              </Button>
              <div style={{ display: 'flex', justifyContent: 'space-between', gap: 12, marginTop: 4 }}>
                <button type="button" className="link" onClick={handleResend} disabled={busy} style={{ background: 'none', border: 0, color: 'var(--tide)', cursor: 'pointer', padding: 0 }}>
                  Resend code
                </button>
                <button
                  type="button"
                  onClick={() => {
                    setVerifyMode(false);
                    setFormError(null);
                    setFormInfo(null);
                  }}
                  style={{ background: 'none', border: 0, color: 'var(--ink-2)', cursor: 'pointer', padding: 0 }}
                >
                  Back
                </button>
              </div>
            </>
          ) : (
            <>
              {signup ? (
                <Field label="First name" htmlFor="name" error={errors.name}>
                  <input id="name" className="input" autoComplete="given-name" value={values.name} onChange={set('name')} aria-invalid={!!errors.name} required />
                </Field>
              ) : null}

              <Field label="Email" htmlFor="email" error={errors.email}>
                <input id="email" className="input" type="email" inputMode="email" autoComplete="email" value={values.email} onChange={set('email')} aria-invalid={!!errors.email} required />
              </Field>

              <Field label="Password" htmlFor="password" error={errors.password} hint={signup ? 'At least 8 characters.' : undefined}>
                <div className="input-group">
                  <input
                    id="password"
                    className="input"
                    type={reveal ? 'text' : 'password'}
                    autoComplete={signup ? 'new-password' : 'current-password'}
                    value={values.password}
                    onChange={set('password')}
                    aria-invalid={!!errors.password}
                    required
                  />
                  <IconButton icon="eye" label={reveal ? 'Hide password' : 'Show password'} on={reveal} onClick={() => setReveal((v) => !v)} />
                </div>
              </Field>

              {!signup ? (
                <div style={{ display: 'flex', justifyContent: 'flex-end', marginTop: -6 }}>
                  <button
                    type="button"
                    className="link"
                    onClick={() => {
                      setForgotMode(true);
                      setErrors({});
                      setFormError(null);
                      setFormInfo(null);
                    }}
                    style={{ background: 'none', border: 0, color: 'var(--tide)', cursor: 'pointer', padding: 0, fontSize: '0.88rem' }}
                  >
                    Forgot password?
                  </button>
                </div>
              ) : null}

              <Button type="submit" variant="primary" size="lg" block loading={busy}>
                {signup ? 'Create account' : 'Sign in'}
              </Button>
            </>
          )}
        </form>

        {!verifyMode && !forgotMode && googleId ? (
          <>
            <div className="auth__or">or</div>
            <button type="button" className="auth__google" onClick={startGoogle} disabled={busy} aria-busy={busy}>
              <span className="auth__google-mark">
                <GoogleGlyph />
              </span>
              <span>{signup ? 'Sign up with Google' : 'Continue with Google'}</span>
            </button>
            <p className="auth__google-note">Google shares your name and email with Pairzee. Nothing else.</p>
          </>
        ) : null}

        {!verifyMode && !forgotMode ? (
          <p className="auth__switch">
            {signup ? 'Already have an account? ' : 'New to Pairzee? '}
            <button type="button" onClick={switchMode}>
              {signup ? 'Sign in' : 'Create an account'}
            </button>
          </p>
        ) : null}
        {signup ? (
          <p className="auth__fine">
            By creating an account you confirm you are 18 or older and agree to our <Link to="/terms">Terms</Link> and <Link to="/privacy">Privacy Policy</Link>.
          </p>
        ) : null}
      </section>
    </div>
  );
}
