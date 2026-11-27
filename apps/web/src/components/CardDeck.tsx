import { useCallback, useEffect, useRef, useState, type KeyboardEvent, type PointerEvent, type ReactNode } from 'react';
import type { ProfileDTO } from '@twyne/shared';
import { cx } from '../lib/format';
import { ProfileCard } from './ProfileCard';

interface Props {
  items: ProfileDTO[];
  index: number;
  onIndex: (i: number) => void;
  renderMenu: (p: ProfileDTO) => ReactNode;
}

const VISIBLE_DEPTH = 3;
const DRAG_START = 8;
const DRAG_COMMIT = 70;

/**
 * A scroll-stack of cards in real 3D depth. The front card is flush with the screen; the ones behind sit
 * further back and a little higher. Moving on sends the front card forward past the viewer while the next
 * one travels up to take its place. It answers the mouse wheel, touch/mouse drag, arrow keys and the buttons
 * in the parent, and never traps the page: wheel events pass through at either end of the deck.
 */
export function CardDeck({ items, index, onIndex, renderMenu }: Props) {
  const stage = useRef<HTMLDivElement>(null);
  const wheel = useRef({ last: 0, step: 0, locked: false });
  const drag = useRef<{ y: number; id: number; active: boolean } | null>(null);
  const suppressClick = useRef(false);
  const [dy, setDy] = useState(0);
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

  /* wheel: native, non-passive listener so we can claim the gesture only when the deck can actually move */
  useEffect(() => {
    const el = stage.current;
    if (!el) return;
    const onWheel = (e: WheelEvent) => {
      if (e.ctrlKey || Math.abs(e.deltaY) < 6 || Math.abs(e.deltaX) > Math.abs(e.deltaY)) return;
      const dir: 1 | -1 = e.deltaY > 0 ? 1 : -1;
      if (dir === 1 ? index >= count - 1 : index <= 0) return;
      e.preventDefault();
      const w = wheel.current;
      const now = performance.now();
      if (now - w.last > 90) w.locked = false; // the previous flick (and its inertia) has ended
      w.last = now;
      if (w.locked || now - w.step < 350) return;
      w.locked = true;
      w.step = now;
      go(dir);
    };
    el.addEventListener('wheel', onWheel, { passive: false });
    return () => el.removeEventListener('wheel', onWheel);
  }, [index, count, go]);

  const onKeyDown = (e: KeyboardEvent<HTMLDivElement>) => {
    const next = ['ArrowDown', 'ArrowRight', 'PageDown'];
    const prev = ['ArrowUp', 'ArrowLeft', 'PageUp'];
    if (next.includes(e.key)) go(1);
    else if (prev.includes(e.key)) go(-1);
    else if (e.key === 'Home') onIndex(0);
    else if (e.key === 'End') onIndex(Math.max(0, count - 1));
    else return;
    e.preventDefault();
  };

  const onPointerDown = (e: PointerEvent<HTMLDivElement>) => {
    if ((e.target as HTMLElement).closest('.menu, [role="menu"], .pcard__menu')) return;
    drag.current = { y: e.clientY, id: e.pointerId, active: false };
  };
  const onPointerMove = (e: PointerEvent<HTMLDivElement>) => {
    const d = drag.current;
    if (!d || d.id !== e.pointerId) return;
    const delta = e.clientY - d.y;
    if (!d.active) {
      if (Math.abs(delta) < DRAG_START) return;
      d.active = true;
      e.currentTarget.setPointerCapture(e.pointerId);
      setDragging(true);
    }
    // rubber-band at the ends so it is clear there is nothing further
    const atEnd = (delta < 0 && index >= count - 1) || (delta > 0 && index <= 0);
    setDy(atEnd ? delta * 0.25 : delta);
  };
  const endDrag = (e: PointerEvent<HTMLDivElement>) => {
    const d = drag.current;
    if (!d || d.id !== e.pointerId) return;
    drag.current = null;
    if (d.active) {
      suppressClick.current = true;
      window.setTimeout(() => (suppressClick.current = false), 0);
      if (e.type !== 'pointercancel') {
        const delta = e.clientY - d.y;
        if (delta <= -DRAG_COMMIT) go(1);
        else if (delta >= DRAG_COMMIT) go(-1);
      }
    }
    setDragging(false);
    setDy(0);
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
        aria-label="People to meet. Use the arrow keys, scroll or swipe to move between people."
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
            style={{ ['--o' as string]: Math.max(o, 0), ['--dy' as string]: o === 0 ? `${dy}px` : '0px', zIndex: 10 - Math.abs(o) }}
            aria-hidden={o !== 0}
            inert={o !== 0}
            aria-label={o === 0 ? `${profile.name}, ${profile.age}` : undefined}
          >
            <ProfileCard profile={profile} front={o === 0} menu={o === 0 ? renderMenu(profile) : undefined} />
          </article>
        ))}
      </div>
      <p className="deck__count" aria-live="polite">
        {current ? (
          <>
            <span className="sr-only">{`${current.name}, ${current.age}. `}</span>
            {index + 1} of {count}
          </>
        ) : null}
      </p>
    </div>
  );
}
