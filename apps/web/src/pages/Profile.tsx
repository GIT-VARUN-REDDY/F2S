import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  BIO_MAX,
  MAX_AGE,
  MIN_AGE,
  MIN_INTERESTS,
  MOODS,
  profileUpdateSchema,
  type Gender,
  type MeDTO,
  type ProfileUpdateInput,
  type UserLite,
} from '@f2s/shared';
import { ApiError, endpoints } from '../lib/api';
import { cx } from '../lib/format';
import { uploadImage } from '../lib/cloudinary';
import { currentPushState, disablePush, enablePush } from '../lib/push';
import { navigate, useSearchParams } from '../lib/router';
import { useSeo } from '../lib/seo';
import { useTheme } from '../lib/theme';
import { useAuth } from '../state/auth';
import { useLive } from '../state/live';
import { useToast } from '../state/toast';
import { Avatar, Button, Chip, Field, Modal, Tabs, Toggle, Verified } from '../ui/kit';
import { GenderPicker, InterestPicker, LocationControl, LookingForPicker, type Coords } from '../components/ProfileFields';
import { PhotoUploader, photosFromDTO, photosToInput, type PhotoItem } from '../components/PhotoUploader';
import { MoodOrb } from '../components/MoodOrb';

type Tab = 'edit' | 'settings';

const yearsAgo = (n: number) => {
  const d = new Date();
  d.setFullYear(d.getFullYear() - n);
  return d.toISOString().slice(0, 10);
};

/** Settings toggles save through the same endpoint as the editor, so they send the full current profile. */
const payloadFrom = (u: MeDTO, over: Partial<ProfileUpdateInput> = {}): ProfileUpdateInput => ({
  name: u.name,
  dob: u.dob?.slice(0, 10) ?? '',
  gender: u.gender!,
  lookingFor: u.lookingFor,
  interests: u.interests as ProfileUpdateInput['interests'],
  bio: u.bio,
  city: u.city,
  photos: u.photos.map((p) => ({ publicId: p.publicId, width: p.width, height: p.height })),
  discoverable: u.discoverable,
  ...over,
});

export default function Profile() {
  const params = useSearchParams();
  const tab: Tab = params.get('tab') === 'settings' ? 'settings' : 'edit';
  useSeo({ title: tab === 'settings' ? 'Settings' : 'Your profile', noindex: true });
  const { user } = useAuth();
  if (!user) return null;

  return (
    <div className="page container container--narrow">
      <header className="profile-head">
        <Avatar name={user.name} photo={user.photos[0]} size={72} />
        <div>
          <h1 className="page__title" style={{ fontSize: 'var(--fs-2xl)' }}>
            {user.name} {user.verification.status === 'verified' ? <Verified /> : null}
          </h1>
          <p className="page__lead" style={{ marginTop: 2 }}>
            {user.email}
          </p>
          {(user.city || user.hasLocation) ? (
            <p className="page__lead" style={{ marginTop: 4, display: 'inline-flex', alignItems: 'center', gap: 6, fontSize: 'var(--fs-sm)' }}>
              <span aria-hidden>📍</span>
              <span>{user.city ? user.city : 'GPS location active'}{user.city && user.hasLocation ? ' · GPS enabled' : ''}</span>
            </p>
          ) : null}
        </div>
      </header>

      <Tabs<Tab>
        label="Profile sections"
        value={tab}
        onChange={(t) => navigate(`/profile?tab=${t}`, { replace: true })}
        items={[
          { id: 'edit', label: 'Edit profile', icon: 'user' },
          { id: 'settings', label: 'Settings', icon: 'settings' },
        ]}
      />

      <div style={{ marginTop: 'var(--sp-5)', display: 'grid', gap: 'var(--sp-5)' }}>{tab === 'edit' ? <EditTab user={user} /> : <SettingsTab user={user} />}</div>
    </div>
  );
}

/* ---------------------------------------------------------------- */

function EditTab({ user }: { user: MeDTO }) {
  const { setUser } = useAuth();
  const toast = useToast();
  const [name, setName] = useState(user.name);
  const [dob, setDob] = useState(user.dob?.slice(0, 10) ?? '');
  const [gender, setGender] = useState<Gender | null>(user.gender);
  const [lookingFor, setLookingFor] = useState<Gender[]>(user.lookingFor);
  const [photos, setPhotos] = useState<PhotoItem[]>(() => photosFromDTO(user.photos));
  const [interests, setInterests] = useState(user.interests);
  const [bio, setBio] = useState(user.bio);
  const [city, setCity] = useState(user.city);
  const [coords, setCoords] = useState<Coords | null>(null);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [busy, setBusy] = useState(false);
  const bounds = useMemo(() => ({ min: yearsAgo(MAX_AGE + 20), max: yearsAgo(MIN_AGE) }), []);

  const dirty =
    name !== user.name ||
    dob !== (user.dob?.slice(0, 10) ?? '') ||
    gender !== user.gender ||
    JSON.stringify(lookingFor) !== JSON.stringify(user.lookingFor) ||
    JSON.stringify(interests) !== JSON.stringify(user.interests) ||
    bio !== user.bio ||
    city !== user.city ||
    !!coords ||
    JSON.stringify(photosToInput(photos)) !== JSON.stringify(photosToInput(photosFromDTO(user.photos)));

  const save = async () => {
    if (photos.some((p) => p.uploading)) return toast.show('Wait for your photos to finish uploading.');
    const payload = payloadFrom(user, {
      name: name.trim(),
      dob,
      gender: gender ?? undefined,
      lookingFor,
      interests: interests as ProfileUpdateInput['interests'],
      bio: bio.trim(),
      city: city.trim(),
      photos: photosToInput(photos),
      ...(coords ? { location: coords } : {}),
    });
    const parsed = profileUpdateSchema.safeParse(payload);
    if (!parsed.success) {
      const e: Record<string, string> = {};
      for (const i of parsed.error.issues) e[String(i.path[0])] ??= i.message;
      setErrors(e);
      toast.error(parsed.error.issues[0]?.message ?? 'Check your details and try again.');
      return;
    }
    setErrors({});
    setBusy(true);
    try {
      const { user: saved } = await endpoints.saveProfile(parsed.data);
      setUser(saved);
      setCoords(null);
      toast.success('Profile saved.');
    } catch (err) {
      toast.error(err instanceof ApiError ? err.message : 'We could not save your profile.');
    } finally {
      setBusy(false);
    }
  };

  return (
    <>
      <MoodPanel user={user} />
      <VerificationPanel user={user} />

      <section className="panel glass glass--xl" aria-labelledby="p-basics">
        <h2 className="panel__title" id="p-basics">
          The basics
        </h2>
        <div className="form-grid">
          <Field label="First name" htmlFor="pf-name" error={errors.name}>
            <input id="pf-name" className="input" value={name} onChange={(e) => setName(e.target.value)} autoComplete="given-name" aria-invalid={!!errors.name} />
          </Field>
          <Field label="Date of birth" htmlFor="pf-dob" error={errors.dob} hint="Only your age is shown to others.">
            <input id="pf-dob" className="input" type="date" min={bounds.min} max={bounds.max} value={dob} onChange={(e) => setDob(e.target.value)} aria-invalid={!!errors.dob} />
          </Field>
        </div>
        <Field label="I am" error={errors.gender}>
          <GenderPicker value={gender} onChange={setGender} label="Your gender" />
        </Field>
        <Field label="I want to meet" error={errors.lookingFor}>
          <LookingForPicker value={lookingFor} onChange={setLookingFor} />
        </Field>
      </section>

      <section className="panel glass glass--xl" aria-labelledby="p-photos">
        <h2 className="panel__title" id="p-photos">
          Photos
        </h2>
        <PhotoUploader value={photos} onChange={setPhotos} error={errors.photos} />
      </section>

      <section className="panel glass glass--xl" aria-labelledby="p-about">
        <h2 className="panel__title" id="p-about">
          About you
        </h2>
        <Field label="Interests" error={errors.interests ?? (interests.length < MIN_INTERESTS ? `Pick at least ${MIN_INTERESTS}.` : null)}>
          <InterestPicker value={interests} onChange={setInterests} />
        </Field>
        <Field label="Bio" htmlFor="pf-bio" error={errors.bio} hint={`${bio.length}/${BIO_MAX}`}>
          <textarea id="pf-bio" className="textarea" maxLength={BIO_MAX + 40} value={bio} onChange={(e) => setBio(e.target.value)} />
        </Field>
        <div className="form-grid">
          <Field label="City" htmlFor="pf-city" hint="Optional.">
            <input id="pf-city" className="input" value={city} onChange={(e) => setCity(e.target.value)} autoComplete="address-level2" />
          </Field>
        </div>
        <LocationControl value={coords} saved={user.hasLocation} onChange={setCoords} />
      </section>

      <InvitePanel />

      <div className={cx('savebar glass glass--solid', dirty && 'is-on')} role="region" aria-label="Save changes" aria-hidden={!dirty}>
        <span>You have unsaved changes.</span>
        <Button variant="primary" loading={busy} onClick={save} tabIndex={dirty ? 0 : -1}>
          Save changes
        </Button>
      </div>
    </>
  );
}

function MoodPanel({ user }: { user: MeDTO }) {
  const { setUser } = useAuth();
  const toast = useToast();
  const set = useCallback(
    async (id: string | null) => {
      try {
        const { user: next } = await endpoints.setMood(id);
        setUser(next);
        toast.show(id ? 'Mood updated.' : 'Mood cleared.');
      } catch (err) {
        toast.error((err as Error).message);
      }
    },
    [setUser, toast],
  );
  return (
    <section className="panel glass glass--xl mood-panel" aria-labelledby="p-mood">
      <MoodOrb mood={user.mood} onCycle={(next) => void set(next)} />
      <div className="mood-panel__body">
        <h2 className="panel__title" id="p-mood">
          Your mood
        </h2>
        <p className="panel__lead">Shown on your card and to your pair. Tap Mochi or pick a mood, tap again to clear.</p>
        <div className="choice-row" role="group" aria-label="Mood">
          {user.mood && !MOODS.some((m) => m.id === user.mood) && (
            <Chip active onClick={() => void set(null)}>Clear current mood</Chip>
          )}
          {MOODS.map((m) => (
            <Chip key={m.id} active={user.mood === m.id} onClick={() => void set(user.mood === m.id ? null : m.id)}>
              <span aria-hidden>{m.emoji}</span> {m.label}
            </Chip>
          ))}
        </div>
      </div>
    </section>
  );
}

function VerificationPanel({ user }: { user: MeDTO }) {
  const { setUser } = useAuth();
  const toast = useToast();
  const input = useRef<HTMLInputElement>(null);
  const [busy, setBusy] = useState(false);
  const status = user.verification.status;

  const pick = async (file: File | undefined) => {
    if (!file) return;
    setBusy(true);
    try {
      const up = await uploadImage('selfie', file);
      const { user: next } = await endpoints.submitVerification(up.publicId);
      setUser(next);
      toast.success('Selfie sent. A moderator will review it soon.');
    } catch (err) {
      toast.error((err as Error).message);
    } finally {
      setBusy(false);
      if (input.current) input.current.value = '';
    }
  };

  const copy = {
    verified: 'Your profile has a verified badge.',
    pending: 'Your selfie is being reviewed. This usually takes a short while.',
    rejected: 'We could not verify that selfie. Try again in good light, facing the camera.',
    none: 'Take a clear selfie to earn a verified badge. A moderator reviews it, and it is never shown to other people.',
  }[status];

  return (
    <section className="panel glass glass--xl" aria-labelledby="p-verify">
      <h2 className="panel__title" id="p-verify">
        Verification {status === 'verified' ? <Verified /> : null}
      </h2>
      <p className="panel__lead">{copy}</p>
      {status !== 'verified' && status !== 'pending' ? (
        <>
          <Button icon="camera" loading={busy} onClick={() => input.current?.click()}>
            {status === 'rejected' ? 'Try again with a new selfie' : 'Verify with a selfie'}
          </Button>
          <input ref={input} type="file" accept="image/*" capture="user" hidden onChange={(e) => void pick(e.target.files?.[0])} />
        </>
      ) : null}
    </section>
  );
}

function InvitePanel() {
  const toast = useToast();
  const [info, setInfo] = useState<{ url: string; joined: number } | null>(null);
  useEffect(() => {
    endpoints
      .invite()
      .then(setInfo)
      .catch(() => undefined);
  }, []);
  if (!info) return null;

  const share = async () => {
    try {
      if (navigator.share) await navigator.share({ title: 'Join me on Pairzee', text: 'Meet me on Pairzee, where two people get their own private space.', url: info.url });
      else {
        await navigator.clipboard.writeText(info.url);
        toast.success('Invite link copied.');
      }
    } catch {
      /* the share sheet was dismissed */
    }
  };
  return (
    <section className="panel glass glass--xl" aria-labelledby="p-invite">
      <h2 className="panel__title" id="p-invite">
        Invite someone
      </h2>
      <p className="panel__lead">
        Share your link. {info.joined ? `${info.joined} ${info.joined === 1 ? 'person has' : 'people have'} joined with it.` : "You'll get a notification when someone joins."}
      </p>
      <div className="invite">
        <input className="input" readOnly value={info.url} aria-label="Your invite link" onFocus={(e) => e.currentTarget.select()} />
        <Button
          icon="copy"
          onClick={() =>
            void navigator.clipboard
              .writeText(info.url)
              .then(() => toast.success('Invite link copied.'))
              .catch(() => toast.error('Copy failed. Select the link and copy it manually.'))
          }
        >
          Copy
        </Button>
        <Button icon="share" variant="primary" onClick={() => void share()}>
          Share
        </Button>
      </div>
    </section>
  );
}

/* ---------------------------------------------------------------- */

function SettingsTab({ user }: { user: MeDTO }) {
  const { setUser, logout } = useAuth();
  const { setDnd } = useLive();
  const toast = useToast();
  const [theme, toggleTheme] = useTheme();
  const [push, setPush] = useState<'unsupported' | 'blocked' | 'off' | 'on'>('off');
  const [blocks, setBlocks] = useState<UserLite[] | null>(null);
  const [deleting, setDeleting] = useState(false);

  useEffect(() => {
    void currentPushState().then(setPush);
    endpoints
      .blocks()
      .then((r) => setBlocks(r.items))
      .catch(() => setBlocks([]));
  }, []);

  const togglePush = async (on: boolean) => {
    try {
      if (on) await enablePush();
      else await disablePush();
      setPush(await currentPushState());
    } catch (err) {
      toast.error((err as Error).message);
      setPush(await currentPushState());
    }
  };

  const setDiscoverable = async (on: boolean) => {
    try {
      const { user: next } = await endpoints.saveProfile(payloadFrom(user, { discoverable: on }));
      setUser(next);
      toast.show(on ? 'You are visible in Discover.' : 'You are hidden from Discover. Your pair is not affected.');
    } catch (err) {
      toast.error((err as Error).message);
    }
  };

  const unblock = async (id: string) => {
    try {
      await endpoints.unblock(id);
      setBlocks((l) => (l ?? []).filter((b) => b.id !== id));
    } catch (err) {
      toast.error((err as Error).message);
    }
  };

  return (
    <>
      <section className="panel glass glass--xl" aria-labelledby="s-look">
        <h2 className="panel__title" id="s-look">
          Appearance and alerts
        </h2>
        <Toggle checked={theme === 'light'} onChange={toggleTheme} title="Light theme" description="Switch between light and dark." />
        <Toggle
          checked={user.settings.dnd}
          onChange={(v) => void setDnd(v).catch((e: Error) => toast.error(e.message))}
          title="Do Not Disturb"
          description="Mutes sounds, toasts and push notifications. Requests still wait in your bell."
        />
        <Toggle
          checked={push === 'on'}
          disabled={push === 'unsupported' || push === 'blocked'}
          onChange={(v) => void togglePush(v)}
          title="Push notifications"
          description={
            push === 'unsupported'
              ? 'This browser does not support push notifications.'
              : push === 'blocked'
                ? 'Notifications are blocked. Allow them in your browser settings.'
                : 'Get requests and messages even when Pairzee is closed.'
          }
        />
      </section>

      <section className="panel glass glass--xl" aria-labelledby="s-priv">
        <h2 className="panel__title" id="s-priv">
          Privacy
        </h2>
        <Toggle checked={user.discoverable} onChange={(v) => void setDiscoverable(v)} title="Show me in Discover" description="Turn off to stop appearing to new people. It does not affect your current pair." />
        <h3 className="panel__sub">Blocked people</h3>
        {blocks === null ? (
          <div className="skeleton" style={{ height: 52, borderRadius: 'var(--r-md)' }} />
        ) : blocks.length ? (
          <ul className="blocked">
            {blocks.map((b) => (
              <li key={b.id}>
                <Avatar name={b.name} photo={b.photo} size={40} />
                <span>{b.name}</span>
                <Button size="sm" onClick={() => void unblock(b.id)}>
                  Unblock
                </Button>
              </li>
            ))}
          </ul>
        ) : (
          <p className="panel__lead">You haven't blocked anyone.</p>
        )}
      </section>

      <section className="panel glass glass--xl" aria-labelledby="s-acct">
        <h2 className="panel__title" id="s-acct">
          Account
        </h2>
        <div className="setting-row">
          <div>
            <strong>Sign out</strong>
            <p className="panel__lead">You will need to sign in again on this device.</p>
          </div>
          <Button icon="logout" onClick={() => void logout().then(() => navigate('/', { replace: true }))}>
            Sign out
          </Button>
        </div>
        <div className="setting-row">
          <div>
            <strong>Delete account</strong>
            <p className="panel__lead">Permanently removes your profile, photos, pair and messages. This cannot be undone.</p>
          </div>
          <Button variant="danger" icon="trash" onClick={() => setDeleting(true)}>
            Delete
          </Button>
        </div>
      </section>

      <DeleteDialog open={deleting} onClose={() => setDeleting(false)} hasPassword={user.hasPassword} />
    </>
  );
}

function DeleteDialog({ open, onClose, hasPassword }: { open: boolean; onClose: () => void; hasPassword: boolean }) {
  const { setUser } = useAuth();
  const toast = useToast();
  const [confirm, setConfirm] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    if (open) {
      setConfirm('');
      setPassword('');
    }
  }, [open]);

  const remove = useCallback(async () => {
    setBusy(true);
    try {
      await endpoints.deleteAccount({ confirm: 'DELETE', password: hasPassword ? password : undefined });
      setUser(null);
      navigate('/', { replace: true });
      toast.show('Your account has been deleted.');
    } catch (err) {
      toast.error((err as Error).message);
    } finally {
      setBusy(false);
    }
  }, [hasPassword, password, setUser, toast]);

  return (
    <Modal
      open={open}
      onClose={onClose}
      title="Delete your account?"
      description="This permanently deletes your profile, photos, pair and messages."
      actions={
        <>
          <Button variant="ghost" onClick={onClose}>
            Keep my account
          </Button>
          <Button variant="danger" loading={busy} disabled={confirm !== 'DELETE' || (hasPassword && !password)} onClick={() => void remove()}>
            Delete forever
          </Button>
        </>
      }
    >
      <div style={{ display: 'grid', gap: 'var(--sp-4)' }}>
        {hasPassword ? (
          <Field label="Your password" htmlFor="del-pass">
            <input id="del-pass" className="input" type="password" autoComplete="current-password" value={password} onChange={(e) => setPassword(e.target.value)} />
          </Field>
        ) : null}
        <Field label="Type DELETE to confirm" htmlFor="del-confirm">
          <input id="del-confirm" className="input" value={confirm} onChange={(e) => setConfirm(e.target.value)} autoComplete="off" />
        </Field>
      </div>
    </Modal>
  );
}
