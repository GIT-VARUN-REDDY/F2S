import { useCallback, useEffect, useRef, useState, type KeyboardEvent, type PointerEvent, type ReactNode } from 'react';
import type { ProfileDTO } from '@f2s/shared';
import { cx } from '../lib/format';
import { ProfileCard } from './ProfileCard';

interface Props {
  items: ProfileDTO[];
  index: number;
  onIndex: (i: number) => void;
  renderMenu: (p: ProfileDTO) => ReactNode;
}

const VISIBLE_DEPTH = 3;
const DRAG_START = 6;
const DRAG_COMMIT = 48;

/**
 * A horizontal side-stack of cards in 3D depth. The front card sits flush; upcoming cards peek out
 * to the right. Swiping left/right, scrolling horizontally or vertically on the deck, or tapping the
 * scroller controls moves smoothly through the stack without blocking vertical page scroll.
 */
export function CardDeck({ items, index, onIndex, renderMenu }: Props) {
  const stage = useRef<HTMLDivElement>(null);
  const wheel = useRef({ last: 0, step: 0, locked: false });
  const drag = useRef<{ x: number; y: number; t: number; id: number; active: boolean } | null>(null);
  const suppressClick = useRef(false);
  const [dx, setDx] = useState(0);
  const [dragging, setDragging] = useState(false);

  const count = items.length;
  const go = useCallback(
    (dir: 1 | -1) => {
      const next = Math.min(count - 1, Math.max(0, index + dir));
      if (next === index) return false;
      onIndex(next);
      return true;
    },
    [count, index, onIndex],
  );

  /* wheel: supports both horizontal trackpad swipes and standard vertical mouse wheel over the deck */
  useEffect(() => {
    const el = stage.current;
    if (!el) return;
    const onWheel = (e: WheelEvent) => {
      if (e.ctrlKey) return;
      const primary = Math.abs(e.deltaX) > Math.abs(e.deltaY) ? e.deltaX : e.deltaY;
      if (Math.abs(primary) < 4) return;
      const dir: 1 | -1 = primary > 0 ? 1 : -1;
      if (dir === 1 ? index >= count - 1 : index <= 0) return;
      e.preventDefault();
      const w = wheel.current;
      const now = performance.now();
      if (now - w.last > 80) w.locked = false;
      w.last = now;
      if (w.locked || now - w.step < 240) return;
      w.locked = true;
      w.step = now;
      go(dir);
    };
    el.addEventListener('wheel', onWheel, { passive: false });
    return () => el.removeEventListener('wheel', onWheel);
  }, [index, count, go]);

  const onKeyDown = (e: KeyboardEvent<HTMLDivElement>) => {
    const next = ['ArrowRight', 'ArrowDown', 'PageDown'];
    const prev = ['ArrowLeft', 'ArrowUp', 'PageUp'];
    if (next.includes(e.key)) go(1);
    else if (prev.includes(e.key)) go(-1);
    else if (e.key === 'Home') onIndex(0);
    else if (e.key === 'End') onIndex(Math.max(0, count - 1));
    else return;
    e.preventDefault();
  };

  const onPointerDown = (e: PointerEvent<HTMLDivElement>) => {
    if ((e.target as HTMLElement).closest('.menu, [role="menu"], .pcard__menu, button')) return;
    drag.current = { x: e.clientX, y: e.clientY, t: performance.now(), id: e.pointerId, active: false };
  };
  const onPointerMove = (e: PointerEvent<HTMLDivElement>) => {
    const d = drag.current;
    if (!d || d.id !== e.pointerId) return;
    const deltaX = e.clientX - d.x;
    const deltaY = e.clientY - d.y;
    if (!d.active) {
      if (Math.abs(deltaX) < DRAG_START) return;
      if (Math.abs(deltaY) > Math.abs(deltaX) * 1.15) {
        drag.current = null;
        return;
      }
      d.active = true;
      e.currentTarget.setPointerCapture(e.pointerId);
      setDragging(true);
    }
    const atEnd = (deltaX < 0 && index >= count - 1) || (deltaX > 0 && index <= 0);
    setDx(atEnd ? deltaX * 0.25 : deltaX);
  };
  const endDrag = (e: PointerEvent<HTMLDivElement>) => {
    const d = drag.current;
    if (!d || d.id !== e.pointerId) return;
    drag.current = null;
    if (d.active) {
      suppressClick.current = true;
      window.setTimeout(() => (suppressClick.current = false), 0);
      if (e.type !== 'pointercancel') {
        const delta = e.clientX - d.x;
        const dt = Math.max(1, performance.now() - d.t);
        const fastFlick = Math.abs(delta) / dt > 0.35 && Math.abs(delta) > 20;
        if (delta <= -DRAG_COMMIT || (fastFlick && delta < 0)) go(1);
        else if (delta >= DRAG_COMMIT || (fastFlick && delta > 0)) go(-1);
      }
    }
    setDragging(false);
    setDx(0);
  };

  const visible = items.map((profile, i) => ({ profile, o: i - index })).filter(({ o }) => o >= -1 && o <= VISIBLE_DEPTH);
  const current = items[index];

  return (
    <div className="deck">
      <div
        ref={stage}
        className={cx('deck__stage', dragging && 'is-dragging')}
        role="group"
        aria-roledescription="carousel"
        aria-label="People to meet. Swipe sideways, use arrow keys or scroll to move between people."
        tabIndex={0}
        onKeyDown={onKeyDown}
        onPointerDown={onPointerDown}
        onPointerMove={onPointerMove}
        onPointerUp={endDrag}
        onPointerCancel={endDrag}
        onClickCapture={(e) => {
          if (suppressClick.current) {
            e.stopPropagation();
            e.preventDefault();
          }
        }}
      >
        {visible.map(({ profile, o }) => (
          <article
            key={profile.id}
            className="dcard"
            data-state={o < 0 ? 'past' : o === 0 ? 'front' : 'back'}
            style={{ ['--o' as string]: Math.max(o, 0), ['--dx' as string]: o === 0 ? `${dx}px` : '0px', zIndex: 10 - Math.abs(o) }}
            aria-hidden={o !== 0}
            inert={o !== 0}
            aria-label={o === 0 ? `${profile.name}, ${profile.age}` : undefined}
          >
            <ProfileCard profile={profile} front={o === 0} menu={o === 0 ? renderMenu(profile) : undefined} />
          </article>
        ))}
      </div>
      <div className="deck__nav">
        <button type="button" className="deck__arrow glass" onClick={() => go(-1)} disabled={index <= 0} aria-label="Previous person">
          ‹
        </button>
        <p className="deck__count" aria-live="polite">
          {current ? (
            <>
              <span className="sr-only">{`${current.name}, ${current.age}. `}</span>
              {index + 1} of {count}
            </>
          ) : null}
        </p>
        <button type="button" className="deck__arrow glass" onClick={() => go(1)} disabled={index >= count - 1} aria-label="Next person">
          ›
        </button>
      </div>
    </div>
  );
}
