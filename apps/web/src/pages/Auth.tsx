import { useEffect, useRef, useState, type FormEvent } from 'react';
import { loginSchema, registerSchema } from '@twyne/shared';
import { ApiError } from '../lib/api';
import { Link, navigate, useSearchParams } from '../lib/router';
import { useSeo } from '../lib/seo';
import { useAuth } from '../state/auth';
import { Button, Field, IconButton } from '../ui/kit';
import { Icon, type IconName } from '../ui/icons';

type Mode = 'signin' | 'signup';
type Errors = Partial<Record<'name' | 'email' | 'password', string>>;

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
  const { login, register, google } = useAuth();
  const params = useSearchParams();
  const next = safeNext(params.get('next'));
  const signup = mode === 'signup';

  useSeo(
    signup
      ? { title: 'Create your account', description: 'Join Twyne, meet your pair, and unlock a private space for games, a shared browser, chat and calls.', path: '/signup' }
      : { title: 'Sign in', description: 'Sign in to Twyne to find your pair.', path: '/signin', noindex: true },
  );

  const [values, setValues] = useState({ name: '', email: '', password: '' });
  const [errors, setErrors] = useState<Errors>({});
  const [formError, setFormError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [reveal, setReveal] = useState(false);
  const googleRef = useRef<HTMLDivElement>(null);

  const set = (k: keyof typeof values) => (e: { target: { value: string } }) => {
    setValues((v) => ({ ...v, [k]: e.target.value }));
    if (errors[k]) setErrors((x) => ({ ...x, [k]: undefined }));
  };

  const land = (onboarded: boolean) => navigate(onboarded ? (next ?? '/') : '/onboarding', { replace: true });

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (busy) return;
    setFormError(null);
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
      const u = signup ? await register(parsed.data as Parameters<typeof register>[0]) : await login(parsed.data as Parameters<typeof login>[0]);
      land(u.onboarded);
    } catch (err) {
      setFormError(err instanceof ApiError ? err.message : 'Something went wrong. Please try again.');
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
        <h2 id="auth-title">{signup ? 'Create your account' : 'Sign in'}</h2>
        <p className="auth__sub">{signup ? 'It takes about two minutes.' : 'Welcome back to Twyne.'}</p>

        <form className="auth__form" onSubmit={submit} noValidate>
          {formError ? (
            <div className="auth__error" role="alert">
              {formError}
            </div>
          ) : null}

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
        </form>

        {GOOGLE_ID ? (
          <>
            <div className="auth__or">or</div>
            <div className="auth__google" ref={googleRef} />
          </>
        ) : null}

        <p className="auth__switch">
          {signup ? 'Already have an account? ' : 'New to Twyne? '}
          <button type="button" onClick={switchMode}>
            {signup ? 'Sign in' : 'Create an account'}
          </button>
        </p>
        {signup ? (
          <p className="auth__fine">
            By creating an account you confirm you are 18 or older and agree to our <Link to="/terms">Terms</Link> and <Link to="/privacy">Privacy Policy</Link>.
          </p>
        ) : null}
      </section>
    </div>
  );
}
