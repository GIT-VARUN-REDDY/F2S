import { RevealImage } from '../ui/RevealImage';
import { useState, type ReactNode } from 'react';
import { GENDER_LABEL, INTERESTS, MOOD_BY_ID, type ProfileDTO } from '@f2s/shared';
import { cx } from '../lib/format';
import { Icon } from '../ui/icons';
import { Verified } from '../ui/kit';

const interestOf = (id: string) => INTERESTS.find((i) => i.id === id);
const moodOf = (id: string | null) => (id ? MOOD_BY_ID[id] : undefined);

/** Match score as a small ring. The number is the meaning; the ring just makes it scannable. */
export function MatchRing({ value }: { value: number }) {
  return (
    <span className="matchring" style={{ ['--v' as string]: value }} role="img" aria-label={`${value}% match`}>
      <b>{value}</b>
    </span>
  );
}

interface Props {
  profile: ProfileDTO;
  /** Only the front card loads full-size photos eagerly and is interactive. */
  front?: boolean;
  menu?: ReactNode;
}

export function ProfileCard({ profile: p, front, menu }: Props) {
  const [photo, setPhoto] = useState(0);
  const photos = p.photos.length ? p.photos : [];
  const current = photos[Math.min(photo, photos.length - 1)];
  const mood = moodOf(p.mood);
  const shared = new Set(p.sharedInterests);

  const step = (dir: 1 | -1) => setPhoto((i) => (i + dir + photos.length) % photos.length);

  return (
    <div className="pcard">
      <div className="pcard__photo">
        {current ? <RevealImage src={current.url} alt={`${p.name}, photo ${photo + 1} of ${photos.length}`} loading={front ? 'eager' : 'lazy'} draggable={false} width={600} height={800} /> : <div className="pcard__ph" aria-hidden>{p.name.slice(0, 1)}</div>}
        {photos.length > 1 && front ? (
          <>
            <button type="button" className="pcard__tap pcard__tap--l" aria-label="Previous photo" onClick={() => step(-1)} tabIndex={-1} />
            <button type="button" className="pcard__tap pcard__tap--r" aria-label="Next photo" onClick={() => step(1)} tabIndex={-1} />
            <div className="pcard__dots" aria-hidden>
              {photos.map((_, i) => (
                <i key={i} className={cx(i === photo && 'is-on')} />
              ))}
            </div>
          </>
        ) : null}
        <div className="pcard__top">
          {p.online ? (
            <span className="pcard__pill pcard__pill--on">
              <i /> Online
            </span>
          ) : (
            <span />
          )}
          {menu}
        </div>
      </div>

      <div className="pcard__info">
        <div className="pcard__head">
          <div className="pcard__title">
            <h3>
              {p.name}, {p.age}
            </h3>
            {p.verified ? <Verified /> : null}
          </div>
          <MatchRing value={p.compat} />
        </div>
        <p className="pcard__meta">
          {GENDER_LABEL[p.gender]}
          {p.city ? ` · ${p.city}` : ''}
          {p.distanceKm != null ? ` · ${p.distanceKm < 1 ? 'under 1' : Math.round(p.distanceKm)} km away` : ''}
        </p>
        {mood ? (
          <p className="pcard__mood">
            <span aria-hidden>{mood.emoji}</span> {mood.label}
          </p>
        ) : null}
        {p.bio ? <p className="pcard__bio">{p.bio}</p> : null}
        <ul className="pcard__tags" aria-label="Interests">
          {[...p.interests.filter((i) => shared.has(i)), ...p.interests.filter((i) => !shared.has(i))].slice(0, 8).map((id) => {
            const d = interestOf(id);
            if (!d) return null;
            return (
              <li key={id} className={cx('chip chip--static', shared.has(id) && 'chip--shared')} title={shared.has(id) ? 'You share this' : undefined}>
                <span aria-hidden>{d.emoji}</span> {d.label}
              </li>
            );
          })}
        </ul>
        {p.relation === 'received' ? (
          <p className="pcard__note">
            <Icon name="bell" /> {p.name} wants to pair with you
          </p>
        ) : null}
      </div>
    </div>
  );
}
