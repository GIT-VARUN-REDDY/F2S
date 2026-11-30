import { useEffect, useRef, useState, type FormEvent } from 'react';
import { loginSchema, registerSchema } from '@f2s/shared';
import { ApiError } from '../lib/api';
import { Link, navigate, useSearchParams } from '../lib/router';
import { useSeo } from '../lib/seo';
import { useAuth } from '../state/auth';
import { Button, Field, IconButton } from '../ui/kit';
import { Icon, type IconName } from '../ui/icons';

type Mode = 'signin' | 'signup';
type Errors = Partial<Record<'name' | 'email' | 'password' | 'code', string>>;

const GOOGLE_ID = import.meta.env.VITE_GOOGLE_CLIENT_ID;

interface GoogleId {
  initialize: (cfg: { client_id: string; callback: (r: { credential: string }) => void; ux_mode?: string }) => void;
  renderButton: (el: HTMLElement, opts: Record<string, unknown>) => void;
}
declare global {
  interface Window {
    google?: { accounts: { id: GoogleId } };
  }
}

let gsiPromise: Promise<void> | null = null;
function loadGoogle(): Promise<void> {
  if (window.google?.accounts) return Promise.resolve();
  gsiPromise ??= new Promise<void>((resolve, reject) => {
    const s = document.createElement('script');
    s.src = 'https://accounts.google.com/gsi/client';
    s.async = true;
    s.onload = () => resolve();
    s.onerror = () => {
      gsiPromise = null;
      reject(new Error('Google sign-in could not load.'));
    };
    document.head.appendChild(s);
  });
  return gsiPromise;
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
  const { login, register, verifyEmail, resendVerification, google } = useAuth();
  const params = useSearchParams();
  const next = safeNext(params.get('next'));
  const signup = mode === 'signup';

  useSeo(
    signup
<<<<<<< Updated upstream
      ? { title: 'Create your account', description: 'Join F2S (Find2Some), meet your pair, and unlock a private space for games, watch parties, chat and calls.', path: '/signup' }
      : { title: 'Sign in', description: 'Sign in to F2S to find your pair.', path: '/signin', noindex: true },
=======
      ? { title: 'Create your account', description: 'Join Pairzee, meet your pair, and unlock a private space for games, a shared browser, chat and calls.', path: '/signup' }
      : { title: 'Sign in', description: 'Sign in to Pairzee to find your pair.', path: '/signin', noindex: true },
>>>>>>> Stashed changes
  );

  const [values, setValues] = useState({ name: '', email: '', password: '', code: '' });
  const [verifyMode, setVerifyMode] = useState(false);
  const [errors, setErrors] = useState<Errors>({});
  const [formError, setFormError] = useState<string | null>(null);
  const [formInfo, setFormInfo] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [reveal, setReveal] = useState(false);
  const googleRef = useRef<HTMLDivElement>(null);

  const set = (k: keyof typeof values) => (e: { target: { value: string } }) => {
    setValues((v) => ({ ...v, [k]: e.target.value }));
    if (errors[k]) setErrors((x) => ({ ...x, [k]: undefined }));
  };

  const land = (onboarded: boolean) => navigate(onboarded ? (next ?? '/') : '/onboarding', { replace: true });

  useEffect(() => {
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

  /* Google Identity Services renders its own button; the credential goes to our API for verification */
  useEffect(() => {
    if (!GOOGLE_ID || !googleRef.current) return;
    let cancelled = false;
    loadGoogle()
      .then(() => {
        if (cancelled || !googleRef.current || !window.google) return;
        window.google.accounts.id.initialize({
          client_id: GOOGLE_ID,
          callback: (r) => {
            setBusy(true);
            setFormError(null);
            google(r.credential)
              .then((u) => land(u.onboarded))
              .catch((err: Error) => setFormError(err.message))
              .finally(() => setBusy(false));
          },
        });
        window.google.accounts.id.renderButton(googleRef.current, {
          theme: 'filled_black',
          size: 'large',
          shape: 'pill',
          width: Math.min(380, googleRef.current.clientWidth || 380),
          text: signup ? 'signup_with' : 'signin_with',
        });
      })
      .catch(() => undefined);
    return () => {
      cancelled = true;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [signup]);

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
        <h2 id="auth-title">{verifyMode ? 'Verify your email' : signup ? 'Create your account' : 'Sign in'}</h2>
        <p className="auth__sub">
          {verifyMode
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

          {verifyMode ? (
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

              <Button type="submit" variant="primary" size="lg" block loading={busy}>
                {signup ? 'Create account' : 'Sign in'}
              </Button>
            </>
          )}
        </form>

        {!verifyMode && GOOGLE_ID ? (
          <>
            <div className="auth__or">or</div>
            <div className="auth__google" ref={googleRef} />
          </>
        ) : null}

        {!verifyMode ? (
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
