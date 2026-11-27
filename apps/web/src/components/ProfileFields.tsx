import { useState } from 'react';
import { GENDERS, GENDER_LABEL, INTERESTS, MAX_INTERESTS, MIN_INTERESTS, type Gender } from '@twyne/shared';
import { Button, Chip } from '../ui/kit';

/** Reusable field groups shared by onboarding and the profile editor, so both look and behave the same. */

export function GenderPicker({ value, onChange, label }: { value: Gender | null; onChange: (g: Gender) => void; label: string }) {
  return (
    <div role="group" aria-label={label} className="choice-row">
      {GENDERS.map((g) => (
        <Chip key={g} active={value === g} onClick={() => onChange(g)}>
          {GENDER_LABEL[g]}
        </Chip>
      ))}
    </div>
  );
}

export function LookingForPicker({ value, onChange }: { value: Gender[]; onChange: (g: Gender[]) => void }) {
  const toggle = (g: Gender) => onChange(value.includes(g) ? value.filter((x) => x !== g) : [...value, g]);
  return (
    <div role="group" aria-label="Who you want to meet" className="choice-row">
      {GENDERS.map((g) => (
        <Chip key={g} active={value.includes(g)} onClick={() => toggle(g)}>
          {GENDER_LABEL[g]}
        </Chip>
      ))}
    </div>
  );
}

export function InterestPicker({ value, onChange }: { value: string[]; onChange: (ids: string[]) => void }) {
  const full = value.length >= MAX_INTERESTS;
  const toggle = (id: string) => {
    if (value.includes(id)) onChange(value.filter((x) => x !== id));
    else if (!full) onChange([...value, id]);
  };
  return (
    <div>
      <div role="group" aria-label="Interests" className="choice-row">
        {INTERESTS.map((i) => (
          <Chip key={i.id} active={value.includes(i.id)} onClick={() => toggle(i.id)}>
            <span aria-hidden>{i.emoji}</span> {i.label}
          </Chip>
        ))}
      </div>
      <p className="field__hint" style={{ marginTop: 10 }} aria-live="polite">
        {value.length} selected. Pick {MIN_INTERESTS} to {MAX_INTERESTS}.
      </p>
    </div>
  );
}

export interface Coords {
  lng: number;
  lat: number;
}

/** Location is optional. It only powers the distance filter and "near you", and is never shown as coordinates. */
export function LocationControl({ value, saved, onChange }: { value: Coords | null; saved: boolean; onChange: (c: Coords) => void }) {
  const [state, setState] = useState<'idle' | 'loading' | 'denied' | 'unsupported'>('idle');
  const have = !!value || saved;

  const locate = () => {
    if (!('geolocation' in navigator)) return setState('unsupported');
    setState('loading');
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        onChange({ lng: pos.coords.longitude, lat: pos.coords.latitude });
        setState('idle');
      },
      () => setState('denied'),
      { enableHighAccuracy: false, timeout: 10_000, maximumAge: 600_000 },
    );
  };

  return (
    <div>
      <Button icon="pin" variant={have ? 'glass' : 'primary'} size="sm" loading={state === 'loading'} onClick={locate}>
        {have ? 'Update my location' : 'Use my location'}
      </Button>
      <p className={state === 'denied' || state === 'unsupported' ? 'field__error' : 'field__hint'} style={{ marginTop: 8 }} role={state === 'denied' ? 'alert' : undefined}>
        {state === 'denied'
          ? 'Location is blocked. Allow it in your browser settings to filter by distance.'
          : state === 'unsupported'
            ? 'This browser cannot share location.'
            : have
              ? 'Location saved. We only use it to sort and filter by distance.'
              : 'Optional. Lets people filter by distance. We never show your exact position.'}
      </p>
    </div>
  );
}
