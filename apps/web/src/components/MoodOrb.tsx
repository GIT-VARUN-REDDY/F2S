import { useEffect, useRef, type CSSProperties, type KeyboardEvent } from 'react';
import { MOODS, type MoodId } from '@f2s/shared';
import { cx } from '../lib/format';

type FaceStyle = 'curious' | 'happy' | 'love' | 'surprised' | 'angry' | 'sleepy';

interface OrbTheme {
  face: FaceStyle;
  light: string;
  base: string;
  dark: string;
  caption: string;
}

const DEFAULT_THEME: OrbTheme = {
  face: 'curious',
  light: '#c5bdff',
  base: '#8170df',
  dark: '#3b286e',
  caption: 'Tap Mochi or pick a mood below',
};

const MOOD_THEMES: Partial<Record<MoodId, OrbTheme>> = {
  chilling: { face: 'curious', light: '#c5bdff', base: '#8170df', dark: '#3b286e', caption: 'Just vibing right now.' },
  play: { face: 'happy', light: '#fff4a8', base: '#edbb51', dark: '#986019', caption: 'Ready for a match!' },
  chat: { face: 'love', light: '#ffd1e6', base: '#ee82b4', dark: '#a12b61', caption: 'Always down to talk.' },
  watch: { face: 'surprised', light: '#c2ffeb', base: '#58c9b1', dark: '#176c68', caption: 'Pass the popcorn!' },
  adventure: { face: 'curious', light: '#b8f3ff', base: '#46e3d2', dark: '#145e66', caption: 'Where are we going?' },
  focus: { face: 'angry', light: '#ffc0a1', base: '#ec664f', dark: '#8a2724', caption: 'Locked in right now.' },
  sleepy: { face: 'sleepy', light: '#d8d6ef', base: '#9390b2', dark: '#494760', caption: 'Five more minutes…' },
};

const clamp = (n: number, a: number, b: number) => Math.max(a, Math.min(b, n));

export function MoodOrb({ mood, onCycle }: { mood: MoodId | null; onCycle: (next: MoodId) => void }) {
  const stageRef = useRef<HTMLDivElement>(null);
  const orbRef = useRef<HTMLDivElement>(null);
  const faceRef = useRef<HTMLDivElement>(null);
  const shadowRef = useRef<HTMLDivElement>(null);
  const kickRef = useRef(0);
  const faceRefState = useRef<FaceStyle>('curious');

  const theme = (mood ? MOOD_THEMES[mood] : undefined) ?? DEFAULT_THEME;
  faceRefState.current = theme.face;

  useEffect(() => {
    kickRef.current = 12;
  }, [mood]);

  useEffect(() => {
    const stage = stageRef.current;
    const orb = orbRef.current;
    const face = faceRef.current;
    const shadow = shadowRef.current;
    if (!stage || !orb || !face || !shadow) return;

    const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    let raf = 0;
    let x = 0;
    let y = 0;
    let vx = 0;
    let vy = 0;
    let tx = 0;
    let ty = 0;
    let px = 0;
    let py = 0;
    let drag = false;
    let downX = 0;
    let downY = 0;
    let lastBlink = 0;
    let blinkEnd = 0;

    const onStageMove = (e: PointerEvent) => {
      const r = stage.getBoundingClientRect();
      px = e.clientX - r.left - r.width / 2;
      py = e.clientY - r.top - r.height / 2;
      const limit = Math.max(0, r.width / 2 - 74);
      tx = clamp(px * (drag ? 1 : 0.18), -limit, limit);
      ty = clamp(py * (drag ? 1 : 0.15), -56, 56);
    };

    const onStageLeave = () => {
      if (!drag) px = py = tx = ty = 0;
    };

    const onOrbDown = (e: PointerEvent) => {
      drag = true;
      downX = e.clientX;
      downY = e.clientY;
      orb.setPointerCapture(e.pointerId);
    };

    const cycleNext = () => {
      const idx = mood ? MOODS.findIndex((m) => m.id === mood) : -1;
      onCycle(MOODS[(idx + 1) % MOODS.length].id);
    };

    const onOrbUp = (e: PointerEvent) => {
      drag = false;
      tx = 0;
      ty = 0;
      if (Math.hypot(e.clientX - downX, e.clientY - downY) < 9) cycleNext();
      else kickRef.current = 20;
    };

    const onOrbCancel = () => {
      drag = false;
      tx = 0;
      ty = 0;
    };

    stage.addEventListener('pointermove', onStageMove);
    stage.addEventListener('pointerleave', onStageLeave);
    orb.addEventListener('pointerdown', onOrbDown);
    orb.addEventListener('pointerup', onOrbUp);
    orb.addEventListener('pointercancel', onOrbCancel);

    const pupils = orb.querySelectorAll<HTMLElement>('.mochi__pupil');

    const frame = (t: number) => {
      const s = t / 1000;
      const f = faceRefState.current;
      const idle = reduced ? 0 : Math.sin(s * (f === 'sleepy' ? 1.4 : 2.4)) * (f === 'sleepy' ? 2 : 5);
      const shake = !reduced && f === 'angry' ? Math.sin(s * 25) * 1.5 : 0;
      const bounce = !reduced && f === 'happy' ? Math.abs(Math.sin(s * 3.8)) * 11 : 0;

      vx = (vx + (tx - x) * 0.045) * 0.83;
      vy = (vy + (ty - y) * 0.045) * 0.83;
      x += vx;
      y += vy;
      kickRef.current *= 0.92;

      const squash = reduced ? 0 : clamp(vy * 0.009, -0.14, 0.14) + Math.sin(s * 14) * kickRef.current * 0.005;
      orb.style.transform = `translate(${x + shake}px,${y + idle - bounce}px) rotate(${clamp(vx * 1.2, -14, 14)}deg) scale(${1 - squash},${1 + squash})`;

      const gx = clamp((px - x) * 0.065, -8, 8);
      const gy = clamp((py - y) * 0.065, -7, 8);
      face.style.transform = `translate(${gx * 0.65}px,${gy * 0.65}px)`;
      pupils.forEach((p) => {
        p.style.transform = `translate(${gx}px,${gy}px)`;
      });
      shadow.style.transform = `translateX(${x}px) scale(${1 - bounce * 0.012})`;

      if (!reduced && t - lastBlink > 3700) {
        lastBlink = t;
        blinkEnd = t + 130;
      }
      orb.classList.toggle('is-blink', t < blinkEnd);
      raf = requestAnimationFrame(frame);
    };

    raf = requestAnimationFrame(frame);
    return () => {
      cancelAnimationFrame(raf);
      stage.removeEventListener('pointermove', onStageMove);
      stage.removeEventListener('pointerleave', onStageLeave);
      orb.removeEventListener('pointerdown', onOrbDown);
      orb.removeEventListener('pointerup', onOrbUp);
      orb.removeEventListener('pointercancel', onOrbCancel);
    };
  }, [mood, onCycle]);

  const onKeyDown = (e: KeyboardEvent<HTMLDivElement>) => {
    if (e.key === 'Enter' || e.key === ' ') {
      e.preventDefault();
      const idx = mood ? MOODS.findIndex((m) => m.id === mood) : -1;
      onCycle(MOODS[(idx + 1) % MOODS.length].id);
    }
  };

  const orbVars = {
    '--mochi-light': theme.light,
    '--mochi-base': theme.base,
    '--mochi-dark': theme.dark,
    '--mochi-glow': `${theme.base}40`,
  } as CSSProperties;

  return (
    <div className="mochi-wrap">
      <div className="mochi-stage" ref={stageRef}>
        <div className="mochi-shadow" ref={shadowRef} aria-hidden="true" />
        <div
          ref={orbRef}
          className={cx('mochi', `mochi--${theme.face}`)}
          style={orbVars}
          role="button"
          tabIndex={0}
          aria-label="Cycle mood"
          onKeyDown={onKeyDown}
        >
          <div className="mochi__face" ref={faceRef}>
            <div className="mochi__eye">
              <div className="mochi__pupil" />
            </div>
            <div className="mochi__eye">
              <div className="mochi__pupil" />
            </div>
          </div>
          <div className="mochi__mouth" />
        </div>
        <span className="mochi-hint" aria-hidden="true">
          MOVE · DRAG · TAP
        </span>
      </div>
      <p className="mochi-caption">{theme.caption}</p>
    </div>
  );
}
