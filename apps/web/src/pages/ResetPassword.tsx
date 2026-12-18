import { useState, type FormEvent } from 'react';
import { resetPasswordSchema } from '@f2s/shared';
import { APK_FILENAME, APK_URL } from '../lib/download';
import { useSearchParams } from '../lib/router';
import { useSeo } from '../lib/seo';
import { Button, Field, IconButton } from '../ui/kit';

/** Landing page for the one-time link Brevo sends from POST /auth/forgot-password. */
export default function ResetPassword() {
  useSeo({ title: 'Choose a new password', noindex: true });
  const params = useSearchParams();
  const token = params.get('token') ?? '';
  const validToken = /^[a-f0-9]{64}$/.test(token);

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
    if (!validToken) {
      setFormError('This link is incomplete or has already been used. Request a fresh one from the Android app.');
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
      const res = await fetch(`${(import.meta.env.VITE_API_URL ?? '').replace(/\/$/, '')}/api/auth/reset-password`, {
        method: 'POST',
        credentials: 'omit',
        referrerPolicy: 'no-referrer',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(parsed.data),
      });
      const body = await res.json().catch(() => null) as { message?: string; error?: { message?: string } } | null;
      if (!res.ok || typeof body?.message !== 'string') {
        setFormError(body?.error?.message ?? 'Could not update your password. Please try again.');
        return;
      }
      setValues({ password: '', confirm: '' });
      setMessage('Password changed.');
      setDone(true);
    } catch {
      setFormError('Could not reach Pairzee. Check your connection and try again.');
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="lost">
      <section className="auth__card glass glass--xl" style={{ marginInline: 'auto' }} aria-labelledby="reset-title">
        <h1 id="reset-title" style={{ fontSize: 'var(--fs-2xl)' }}>
          {done ? 'Password updated' : 'Choose a new password'}
        </h1>
        <p className="auth__sub">
          {done
            ? 'Open the Pairzee Android app and use your new password.'
            : 'This one-time email link lets you choose a new password for the Android app.'}
        </p>

        {done ? (
          <div className="auth__form">
            <p role="status" style={{ color: 'var(--ink-2)' }}>
              {message}
            </p>
            <a href={APK_URL} download={APK_FILENAME} target="_blank" rel="noopener noreferrer" className="btn btn--primary btn--lg btn--block">
              Download the Android app
            </a>
          </div>
        ) : !validToken ? (
          <p role="status">This link is incomplete. Request a fresh one from the Pairzee Android app.</p>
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
          </form>
        )}
      </section>
    </div>
  );
}
