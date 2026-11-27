import type { CSSProperties } from 'react';
import { useAuth } from '../state/auth';
import { useLive, type Burst } from '../state/live';

/** Stable pseudo-randomness from the burst id, so every re-render draws the same particles. */
function hash(s: string): number {
  let h = 2166136261;
  for (let i = 0; i < s.length; i++) h = Math.imul(h ^ s.charCodeAt(i), 16777619);
  return h >>> 0;
}

const PARTICLES = 7;

function BurstView({ burst }: { burst: Burst }) {
  const h = hash(burst.id);
  const base = 14 + (h % 72); // % of viewport width the burst rises from
  return (
    <>
      {Array.from({ length: PARTICLES }, (_, i) => {
        const r = hash(`${burst.id}:${i}`);
        const style = {
          '--x': `${base + ((r % 17) - 8)}vw`,
          '--drift': `${((r >> 5) % 90) - 45}px`,
          '--dur': `${2200 + ((r >> 9) % 900)}ms`,
          '--delay': `${i * 70}ms`,
          '--size': `${26 + ((r >> 13) % 22)}px`,
          '--spin': `${((r >> 17) % 50) - 25}deg`,
        } as CSSProperties;
        return (
          <span key={i} className="burst" style={style}>
            {burst.emoji}
          </span>
        );
      })}
    </>
  );
}

/** Full-screen, click-through layer: a quick reaction both people see at the same moment. */
export function EmojiLayer() {
  const { bursts, pair } = useLive();
  const { user } = useAuth();
  const last = bursts[bursts.length - 1];
  const sender = last ? (last.from === user?.id ? 'You' : (pair?.partner.name ?? 'Your pair')) : '';

  return (
    <>
      <div className="bursts" aria-hidden="true">
        {bursts.map((b) => (
          <BurstView key={b.id} burst={b} />
        ))}
      </div>
      <div className="sr-only" role="status" aria-live="polite">
        {last ? `${sender} sent ${last.emoji}` : ''}
      </div>
    </>
  );
}
