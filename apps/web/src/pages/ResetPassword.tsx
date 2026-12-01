import { useState, type FormEvent } from 'react';
import { resetPasswordSchema } from '@f2s/shared';
import { ApiError } from '../lib/api';
import { Link, useSearchParams } from '../lib/router';
import { useSeo } from '../lib/seo';
import { useAuth } from '../state/auth';
import { Button, Field, IconButton } from '../ui/kit';

/** Landing page for the one-time link Brevo sends from POST /auth/forgot-password. */
export default function ResetPassword() {
  useSeo({ title: 'Choose a new password', noindex: true });
  const params = useSearchParams();
  const token = params.get('token') ?? '';
  const { resetPassword } = useAuth();

  const [values, setValues] = useState({ password: '', confirm: '' });
  const [reveal, setReveal] = useState(false);
  const [errors, setErrors] = useState<{ password?: string; confirm?: string }>({});
  const [formError, setFormError] = useState<string | null>(null);
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);
  const [done, setDone] = useState(false);

  const set = (k: 'password' | 'confirm') => (e: { target: { value: string } }) => {
    const value = e.target.value;
    setValues((v) => ({ ...v, [k]: value }));
    if (errors[k]) setErrors((x) => ({ ...x, [k]: undefined }));
    if (formError) setFormError(null);
  };

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (busy) return;
    if (!/^[a-f0-9]{64}$/.test(token)) {
      setFormError('This link is incomplete or has already been used. Request a fresh one from the sign-in page.');
      return;
    }
    const parsed = resetPasswordSchema.safeParse({ token, password: values.password });
    if (!parsed.success) {
      setErrors({ password: parsed.error.issues[0]?.message ?? 'Use at least 8 characters.' });
      return;
    }
    if (values.password !== values.confirm) {
      setErrors({ confirm: 'Both passwords must match.' });
      return;
    }
    setErrors({});
    setFormError(null);
    setBusy(true);
    try {
      const res = await resetPassword({ token, password: parsed.data.password });
      setValues({ password: '', confirm: '' });
      setMessage(res.message);
      setDone(true);
    } catch (err) {
      setFormError(err instanceof ApiError ? err.message : 'Could not update your password. Please try again.');
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="lost">
      <section className="auth__card glass glass--xl" style={{ marginInline: 'auto' }} aria-labelledby="reset-title">
        <h2 id="reset-title" style={{ fontSize: 'var(--fs-2xl)' }}>
          {done ? 'Password updated' : 'Choose a new password'}
        </h2>
        <p className="auth__sub">
          {done
            ? 'Your other devices were signed out. Use the new password from now on.'
            : 'Pick something only you know. The link works once, so this page is your only chance to finish.'}
        </p>

        {done ? (
          <div className="auth__form">
            <p role="status" style={{ color: 'var(--ink-2)' }}>
              {message}
            </p>
            <Link to="/signin" className="btn btn--primary btn--lg btn--block">
              Sign in
            </Link>
          </div>
        ) : (
          <form className="auth__form" onSubmit={submit} noValidate>
            {formError ? (
              <div className="auth__error" role="alert">
                {formError}
              </div>
            ) : null}

            <Field label="New password" htmlFor="reset-password" error={errors.password} hint="At least 8 characters.">
              <div className="input-group">
                <input
                  id="reset-password"
                  className="input"
                  type={reveal ? 'text' : 'password'}
                  autoComplete="new-password"
                  value={values.password}
                  onChange={set('password')}
                  aria-invalid={!!errors.password}
                  autoFocus
                  required
                />
                <IconButton icon="eye" label={reveal ? 'Hide password' : 'Show password'} on={reveal} onClick={() => setReveal((v) => !v)} />
              </div>
            </Field>

            <Field label="Repeat new password" htmlFor="reset-confirm" error={errors.confirm}>
              <input
                id="reset-confirm"
                className="input"
                type={reveal ? 'text' : 'password'}
                autoComplete="new-password"
                value={values.confirm}
                onChange={set('confirm')}
                aria-invalid={!!errors.confirm}
                required
              />
            </Field>

            <Button type="submit" variant="primary" size="lg" block loading={busy}>
              Save new password
            </Button>

            <p className="auth__switch" style={{ marginTop: 0 }}>
              <Link to="/signin">Back to sign in</Link>
            </p>
          </form>
        )}
      </section>
    </div>
  );
}
