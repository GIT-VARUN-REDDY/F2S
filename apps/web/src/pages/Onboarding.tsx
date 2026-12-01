import { useEffect, useMemo, useRef, useState } from 'react';
import {
  BIO_MAX,
  MAX_AGE,
  MIN_AGE,
  MIN_INTERESTS,
  isAdultDob,
  nameSchema,
  type Gender,
  type ProfileUpdateInput,
} from '@f2s/shared';
import { ApiError, endpoints } from '../lib/api';
import { navigate } from '../lib/router';
import { useSeo } from '../lib/seo';
import { useAuth } from '../state/auth';
import { useToast } from '../state/toast';
import { Button, Field, Toggle } from '../ui/kit';
import { GenderPicker, InterestPicker, LocationControl, LookingForPicker, type Coords } from '../components/ProfileFields';
import { PhotoUploader, photosFromDTO, photosToInput, type PhotoItem } from '../components/PhotoUploader';
import { cx } from '../lib/format';

const STEPS = [
  { title: 'Tell us about you', lead: 'This is what people see first. You can change it any time.' },
  { title: 'Add your photos', lead: 'Real photos build trust. People only see profiles with at least one.' },
  { title: 'What are you into?', lead: 'Shared interests make the first hello easy.' },
] as const;

const yearsAgo = (n: number) => {
  const d = new Date();
  d.setFullYear(d.getFullYear() - n);
  return d.toISOString().slice(0, 10);
};

export default function Onboarding() {
  const { user, setUser } = useAuth();
  const toast = useToast();
  useSeo({ title: 'Set up your profile', noindex: true });

  const [step, setStep] = useState(0);
  const [name, setName] = useState(user?.name ?? '');
  const [dob, setDob] = useState(user?.dob?.slice(0, 10) ?? '');
  const [gender, setGender] = useState<Gender | null>(user?.gender ?? null);
  const [lookingFor, setLookingFor] = useState<Gender[]>(user?.lookingFor ?? []);
  const [photos, setPhotos] = useState<PhotoItem[]>(() => photosFromDTO(user?.photos ?? []));
  const [interests, setInterests] = useState<string[]>(user?.interests ?? []);
  const [bio, setBio] = useState(user?.bio ?? '');
  const [city, setCity] = useState(user?.city ?? '');
  const [coords, setCoords] = useState<Coords | null>(null);
  const [discoverable, setDiscoverable] = useState(user?.discoverable ?? true);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [busy, setBusy] = useState(false);
  const heading = useRef<HTMLHeadingElement>(null);

  /* move focus to the new step's heading so keyboard and screen-reader users land in the right place */
  useEffect(() => {
    heading.current?.focus();
  }, [step]);

  const bounds = useMemo(() => ({ min: yearsAgo(MAX_AGE + 20), max: yearsAgo(MIN_AGE) }), []);

  const validate = (s: number): Record<string, string> => {
    const e: Record<string, string> = {};
    if (s === 0) {
      const n = nameSchema.safeParse(name);
      if (!n.success) e.name = n.error.issues[0]?.message ?? 'Enter your name';
      if (!dob) e.dob = 'Enter your date of birth';
      else if (!isAdultDob(dob)) e.dob = `You must be at least ${MIN_AGE} to use Pairzee`;
      if (!gender) e.gender = 'Choose one';
      if (!lookingFor.length) e.lookingFor = 'Pick at least one';
    } else if (s === 1) {
      if (photos.some((p) => p.uploading)) e.photos = 'Wait for your photos to finish uploading.';
      else if (!photosToInput(photos).length) e.photos = 'Add at least one photo.';
    } else {
      if (interests.length < MIN_INTERESTS) e.interests = `Pick at least ${MIN_INTERESTS} interests.`;
      if (bio.length > BIO_MAX) e.bio = `Keep it under ${BIO_MAX} characters.`;
    }
    return e;
  };

  const advance = async () => {
    const e = validate(step);
    setErrors(e);
    if (Object.keys(e).length) return;
    if (step < STEPS.length - 1) return setStep(step + 1);

    setBusy(true);
    try {
      const payload: ProfileUpdateInput = {
        name: name.trim(),
        dob,
        gender: gender!,
        lookingFor,
        interests: interests as ProfileUpdateInput['interests'],
        bio: bio.trim(),
        city: city.trim(),
        photos: photosToInput(photos),
        discoverable,
        ...(coords ? { location: coords } : {}),
      };
      const { user: saved } = await endpoints.saveProfile(payload);
      setUser(saved);
      try {
        localStorage.setItem('pairzee.discoverTutorialPending', '1');
      } catch {
        // ignore storage errors
      }
      toast.success('Your profile is live. Time to find your pair.');
      navigate('/', { replace: true });
    } catch (err) {
      toast.error(err instanceof ApiError ? err.message : 'We could not save your profile. Please try again.');
    } finally {
      setBusy(false);
    }
  };

  const last = step === STEPS.length - 1;

  return (
    <div className="onboard">
      <section className="onboard__card glass glass--xl" aria-labelledby="onboard-title">
        <div className="progress" role="progressbar" aria-label="Profile setup" aria-valuemin={1} aria-valuemax={STEPS.length} aria-valuenow={step + 1}>
          {STEPS.map((s, i) => (
            <span key={s.title} className={cx('progress__seg', i <= step && 'is-done')} />
          ))}
        </div>
        <p className="progress__label">
          Step {step + 1} of {STEPS.length}
        </p>
        <h1 id="onboard-title" ref={heading} tabIndex={-1} style={{ outline: 'none' }}>
          {STEPS[step]!.title}
        </h1>
        <p className="onboard__lead">{STEPS[step]!.lead}</p>

        <form
          className="onboard__body"
          noValidate
          onSubmit={(e) => {
            e.preventDefault();
            void advance();
          }}
        >
          {step === 0 ? (
            <>
              <Field label="First name" htmlFor="ob-name" error={errors.name}>
                <input id="ob-name" className="input" autoComplete="given-name" value={name} onChange={(e) => setName(e.target.value)} aria-invalid={!!errors.name} />
              </Field>
              <Field label="Date of birth" htmlFor="ob-dob" error={errors.dob} hint="Only your age is shown to others.">
                <input id="ob-dob" className="input" type="date" min={bounds.min} max={bounds.max} value={dob} onChange={(e) => setDob(e.target.value)} aria-invalid={!!errors.dob} autoComplete="bday" />
              </Field>
              <Field label="I am" error={errors.gender}>
                <GenderPicker value={gender} onChange={setGender} label="Your gender" />
              </Field>
              <Field label="I want to meet" error={errors.lookingFor}>
                <LookingForPicker value={lookingFor} onChange={setLookingFor} />
              </Field>
            </>
          ) : null}

          {step === 1 ? <PhotoUploader value={photos} onChange={setPhotos} error={errors.photos} /> : null}

          {step === 2 ? (
            <>
              <Field label="Interests" error={errors.interests}>
                <InterestPicker value={interests} onChange={setInterests} />
              </Field>
              <Field label="About you" htmlFor="ob-bio" error={errors.bio} hint={`${bio.length}/${BIO_MAX}. A line or two is plenty.`}>
                <textarea id="ob-bio" className="textarea" maxLength={BIO_MAX + 40} value={bio} onChange={(e) => setBio(e.target.value)} placeholder="Board game villain. Will trade playlists for snacks." />
              </Field>
              <Field label="City" htmlFor="ob-city" hint="Optional.">
                <input id="ob-city" className="input" autoComplete="address-level2" value={city} onChange={(e) => setCity(e.target.value)} />
              </Field>
              <LocationControl value={coords} saved={!!user?.hasLocation} onChange={setCoords} />
              <Toggle checked={discoverable} onChange={setDiscoverable} title="Show me in Discover" description="You can pause this any time in Settings." />
            </>
          ) : null}

          <div className="onboard__actions">
            {step > 0 ? (
              <Button variant="ghost" onClick={() => setStep(step - 1)} disabled={busy}>
                Back
              </Button>
            ) : (
              <span />
            )}
            <Button type="submit" variant="primary" size="lg" loading={busy}>
              {last ? 'Finish profile' : 'Continue'}
            </Button>
          </div>
        </form>
      </section>
    </div>
  );
}
