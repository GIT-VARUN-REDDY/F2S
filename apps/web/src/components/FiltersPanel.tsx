import { GENDERS, GENDER_LABEL, INTERESTS, MAX_AGE, MIN_AGE, type DiscoverFilters, type Gender } from '@f2s/shared';
import { Button, Chip, Field, RangeSlider, SingleSlider, Toggle } from '../ui/kit';
import { Link } from '../lib/router';

export const DEFAULT_FILTERS: DiscoverFilters = {
  gender: [],
  interests: [],
  ageMin: MIN_AGE,
  ageMax: MAX_AGE,
  distance: null,
  online: false,
  verified: false,
};

const KEY = 'pairzee-filters';

export function loadFilters(): DiscoverFilters {
  try {
    const raw = JSON.parse(localStorage.getItem(KEY) ?? 'null') as Partial<DiscoverFilters> | null;
    if (!raw) return DEFAULT_FILTERS;
    const ageMin = Math.min(MAX_AGE, Math.max(MIN_AGE, Number(raw.ageMin) || MIN_AGE));
    const ageMax = Math.min(MAX_AGE, Math.max(ageMin, Number(raw.ageMax) || MAX_AGE));
    return {
      gender: (raw.gender ?? []).filter((g): g is Gender => (GENDERS as readonly string[]).includes(g)),
      interests: (raw.interests ?? []).filter((i) => INTERESTS.some((d) => d.id === i)),
      ageMin,
      ageMax,
      distance: raw.distance && raw.distance > 0 ? raw.distance : null,
      online: !!raw.online,
      verified: !!raw.verified,
    };
  } catch {
    return DEFAULT_FILTERS;
  }
}
export function saveFilters(f: DiscoverFilters) {
  try {
    localStorage.setItem(KEY, JSON.stringify(f));
  } catch {
    /* filters just won't be remembered */
  }
}

export const isDefault = (f: DiscoverFilters) => JSON.stringify(f) === JSON.stringify(DEFAULT_FILTERS);
export const activeCount = (f: DiscoverFilters) =>
  (f.gender.length ? 1 : 0) +
  (f.interests.length ? 1 : 0) +
  (f.ageMin !== MIN_AGE || f.ageMax !== MAX_AGE ? 1 : 0) +
  (f.distance ? 1 : 0) +
  (f.online ? 1 : 0) +
  (f.verified ? 1 : 0);

/** Slider runs 5..205 km; the top stop means "any distance". */
const DIST_MIN = 5;
const DIST_ANY = 205;

interface Props {
  value: DiscoverFilters;
  onChange: (f: DiscoverFilters) => void;
  locationMissing: boolean;
}

export function FiltersPanel({ value, onChange, locationMissing }: Props) {
  const set = <K extends keyof DiscoverFilters>(k: K, v: DiscoverFilters[K]) => onChange({ ...value, [k]: v });
  const toggle = <T extends string>(list: T[], item: T) => (list.includes(item) ? list.filter((x) => x !== item) : [...list, item]);

  return (
    <div className="filters">
      <Field label="Show me">
        <div role="group" aria-label="Gender" className="choice-row">
          {GENDERS.map((g) => (
            <Chip key={g} active={value.gender.includes(g)} onClick={() => set('gender', toggle(value.gender, g))}>
              {GENDER_LABEL[g]}
            </Chip>
          ))}
        </div>
        <span className="field__hint">
          {value.gender.length ? 'This replaces "I want to meet" on your profile.' : 'Empty uses the "I want to meet" saved on your profile.'}
        </span>
      </Field>

      <Field label={`Age: ${value.ageMin} to ${value.ageMax === MAX_AGE ? `${MAX_AGE}+` : value.ageMax}`}>
        <RangeSlider min={MIN_AGE} max={MAX_AGE} value={[value.ageMin, value.ageMax]} onChange={([lo, hi]) => onChange({ ...value, ageMin: lo, ageMax: hi })} label="Age" />
      </Field>

      <Field label={`Distance: ${value.distance ? `within ${value.distance} km` : 'any'}`}>
        <SingleSlider
          min={DIST_MIN}
          max={DIST_ANY}
          step={5}
          value={value.distance ?? DIST_ANY}
          onChange={(n) => set('distance', n >= DIST_ANY ? null : n)}
          label="Maximum distance in kilometres"
        />
        {locationMissing ? (
          <span className="field__hint">
            Distance needs your location. <Link to="/profile?tab=edit" style={{ textDecoration: 'underline' }}>Add it in your profile</Link>.
          </span>
        ) : null}
      </Field>

      <Toggle checked={value.online} onChange={(v) => set('online', v)} title="Online now" description="Only people active right now." />
      <Toggle checked={value.verified} onChange={(v) => set('verified', v)} title="Verified only" description="Profiles that passed a selfie check." />

      <Field label="Interests">
        <div role="group" aria-label="Interests" className="choice-row">
          {INTERESTS.map((i) => (
            <Chip key={i.id} active={value.interests.includes(i.id)} onClick={() => set('interests', toggle(value.interests, i.id))}>
              <span aria-hidden>{i.emoji}</span> {i.label}
            </Chip>
          ))}
        </div>
      </Field>

      <Button variant="ghost" block disabled={isDefault(value)} onClick={() => onChange(DEFAULT_FILTERS)}>
        Reset filters
      </Button>
    </div>
  );
}
