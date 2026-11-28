import { useEffect, useRef } from 'react';

const INTERACTIVE_SELECTOR =
  'a, button, summary, [role="button"], [role="tab"], .chip, .gamecard, label[for]';
const TEXT_SELECTOR = 'input:not([type="range"]):not([type="checkbox"]):not([type="radio"]), textarea, [contenteditable="true"]';
const NATIVE_YIELD_SELECTOR = 'canvas, iframe, video, select';

/**
 * Precision 1:1 core pointer + spring-lagged 3D liquid glass bubble ring
 * for desktop mouse pointers. Context-morphs on hover/click/text inputs and yields
 * cleanly over drawing canvases, games, media, and touch interactions.
 */
export function CustomCursor() {
  const wrapRef = useRef<HTMLDivElement>(null);
  const dotRef = useRef<HTMLDivElement>(null);
  const ringRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const fine = window.matchMedia('(hover: hover) and (pointer: fine)');
    const reduced = window.matchMedia('(prefers-reduced-motion: reduce)');
    if (!fine.matches || reduced.matches) return;

    const wrap = wrapRef.current;
    const dot = dotRef.current;
    const ring = ringRef.current;
    if (!wrap || !dot || !ring) return;

    const root = document.documentElement;
    let enabled = false;
    let visible = false;
    let raf = 0;

    let mx = -200;
    let my = -200;
    let rx = -200;
    let ry = -200;

    const setMode = (mode: 'default' | 'hover' | 'text' | 'hidden') => {
      wrap.dataset.mode = mode;
    };

    const show = () => {
      if (!enabled) {
        enabled = true;
        root.classList.add('has-custom-cursor');
      }
      if (!visible) {
        visible = true;
        wrap.classList.add('is-visible');
      }
    };

    const hide = () => {
      visible = false;
      wrap.classList.remove('is-visible', 'is-down');
    };

    const tick = () => {
      raf = 0;
      dot.style.transform = `translate3d(${mx}px, ${my}px, 0)`;

      rx += (mx - rx) * 0.24;
      ry += (my - ry) * 0.24;
      ring.style.transform = `translate3d(${rx}px, ${ry}px, 0)`;

      if (visible && (Math.abs(mx - rx) > 0.15 || Math.abs(my - ry) > 0.15)) {
        raf = window.requestAnimationFrame(tick);
      }
    };

    const schedule = () => {
      if (!raf) raf = window.requestAnimationFrame(tick);
    };

    const onMove = (e: PointerEvent) => {
      if (e.pointerType && e.pointerType !== 'mouse') {
        if (enabled) {
          enabled = false;
          root.classList.remove('has-custom-cursor');
          hide();
        }
        return;
      }

      const firstAppear = !visible;
      mx = e.clientX;
      my = e.clientY;
      if (firstAppear) {
        rx = mx;
        ry = my;
      }
      show();

      const target = e.target as HTMLElement | null;
      if (!target || target.closest(NATIVE_YIELD_SELECTOR)) {
        setMode('hidden');
      } else if (target.closest(TEXT_SELECTOR)) {
        setMode('text');
      } else if (target.closest(INTERACTIVE_SELECTOR)) {
        setMode('hover');
      } else {
        setMode('default');
      }

      schedule();
    };

    const onDown = (e: PointerEvent) => {
      if (e.pointerType && e.pointerType !== 'mouse') return;
      wrap.classList.add('is-down');
    };

    const onUp = () => {
      wrap.classList.remove('is-down');
    };

    window.addEventListener('pointermove', onMove, { passive: true });
    window.addEventListener('pointerdown', onDown, { passive: true });
    window.addEventListener('pointerup', onUp, { passive: true });
    document.addEventListener('mouseleave', hide);
    window.addEventListener('blur', hide);

    return () => {
      if (raf) window.cancelAnimationFrame(raf);
      window.removeEventListener('pointermove', onMove);
      window.removeEventListener('pointerdown', onDown);
      window.removeEventListener('pointerup', onUp);
      document.removeEventListener('mouseleave', hide);
      window.removeEventListener('blur', hide);
      root.classList.remove('has-custom-cursor');
    };
  }, []);

  return (
    <div ref={wrapRef} className="f2s-cursor" data-mode="default" aria-hidden="true">
      <div ref={ringRef} className="f2s-cursor__ring" />
      <div ref={dotRef} className="f2s-cursor__dot" />
    </div>
  );
}

