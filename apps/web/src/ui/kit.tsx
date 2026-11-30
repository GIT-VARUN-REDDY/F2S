

import { RevealImage } from './RevealImage';
import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useId,
  useLayoutEffect,
  useRef,
  useState,
  type ButtonHTMLAttributes,
  type ReactNode,
} from 'react';
import { createPortal } from 'react-dom';
import type { PhotoDTO } from '@f2s/shared';
import { cx, initials } from '../lib/format';
import { Icon, type IconName } from './icons';
import { useTheme } from '../lib/theme';

/* ------------------------------------------------------------------ */
/* Buttons                                                             */
/* ------------------------------------------------------------------ */

interface ButtonProps extends ButtonHTMLAttributes<HTMLButtonElement> {
  variant?: 'primary' | 'glass' | 'ghost' | 'danger';
  size?: 'sm' | 'md' | 'lg';
  block?: boolean;
  loading?: boolean;
  icon?: IconName;
}

export function Button({ variant = 'glass', size = 'md', block, loading, icon, className, children, disabled, type = 'button', ...rest }: ButtonProps) {
  return (
    <button
      type={type}
      className={cx('btn', `btn--${variant}`, size !== 'md' && `btn--${size}`, block && 'btn--block', loading && 'is-loading', className)}
      disabled={disabled || loading}
      aria-busy={loading || undefined}
      {...rest}
    >
      {icon ? <Icon name={icon} /> : null}
      {children}
    </button>
  );
}

interface IconButtonProps extends Omit<ButtonHTMLAttributes<HTMLButtonElement>, 'children'> {
  icon: IconName;
  label: string;
  tone?: 'plain' | 'glass' | 'danger';
  on?: boolean;
  round?: boolean;
}

export function IconButton({ icon, label, tone = 'plain', on, round, className, type = 'button', ...rest }: IconButtonProps) {
  return (
    <button
      type={type}
      aria-label={label}
      title={label}
      className={cx('iconbtn', tone === 'glass' && 'iconbtn--glass', tone === 'danger' && 'iconbtn--danger', round && 'iconbtn--round', on && 'is-on', className)}
      {...rest}
    >
      <Icon name={icon} />
    </button>
  );
}

export function Chip({ active, children, onClick, shared, className }: { active?: boolean; children: ReactNode; onClick?: () => void; shared?: boolean; className?: string }) {
  if (!onClick) return <span className={cx('chip chip--static', shared && 'chip--shared', className)}>{children}</span>;
  return (
    <button type="button" className={cx('chip', className)} aria-pressed={!!active} onClick={onClick}>
      {children}
    </button>
  );
}

/* ------------------------------------------------------------------ */
/* Form                                                                */
/* ------------------------------------------------------------------ */

export function Field({ label, hint, error, children, htmlFor }: { label: string; hint?: string; error?: string | null; children: ReactNode; htmlFor?: string }) {
  return (
    <div className="field">
      <label htmlFor={htmlFor}>{label}</label>
      {children}
      {error ? (
        <span className="field__error" role="alert">
          {error}
        </span>
      ) : hint ? (
        <span className="field__hint">{hint}</span>
      ) : null}
    </div>
  );
}

export function Toggle({ checked, onChange, title, description, disabled }: { checked: boolean; onChange: (v: boolean) => void; title: string; description?: string; disabled?: boolean }) {
  const id = useId();
  return (
    <div className="toggle" onClick={() => !disabled && onChange(!checked)}>
      <span className="toggle__text">
        <span className="toggle__title" id={id}>
          {title}
        </span>
        {description ? <span className="toggle__desc">{description}</span> : null}
      </span>
      <button type="button" role="switch" aria-checked={checked} aria-labelledby={id} disabled={disabled} className="switch" onClick={(e) => { e.stopPropagation(); onChange(!checked); }} />
    </div>
  );
}

/** Two-thumb range. Two stacked native inputs keep it keyboard- and screen-reader-accessible for free. */
export function RangeSlider({ min, max, value, onChange, label }: { min: number; max: number; value: [number, number]; onChange: (v: [number, number]) => void; label: string }) {
  const [lo, hi] = value;
  const pct = (n: number) => ((n - min) / (max - min)) * 100;
  return (
    <div className="range">
      <div className="range__track" />
      <div className="range__fill" style={{ left: `${pct(lo)}%`, right: `${100 - pct(hi)}%` }} />
      <input type="range" min={min} max={max} value={lo} aria-label={`${label} minimum`} onChange={(e) => onChange([Math.min(Number(e.target.value), hi), hi])} />
      <input type="range" min={min} max={max} value={hi} aria-label={`${label} maximum`} onChange={(e) => onChange([lo, Math.max(Number(e.target.value), lo)])} />
    </div>
  );
}

export function SingleSlider({ min, max, value, onChange, label, step = 1 }: { min: number; max: number; value: number; onChange: (v: number) => void; label: string; step?: number }) {
  const pct = ((value - min) / (max - min)) * 100;
  return (
    <div className="range">
      <div className="range__track" />
      <div className="range__fill" style={{ left: 0, right: `${100 - pct}%` }} />
      <input type="range" min={min} max={max} step={step} value={value} aria-label={label} onChange={(e) => onChange(Number(e.target.value))} />
    </div>
  );
}

/* ------------------------------------------------------------------ */
/* Identity                                                            */
/* ------------------------------------------------------------------ */

export function Avatar({ name, photo, size = 40, online }: { name: string; photo?: PhotoDTO | null; size?: number; online?: boolean }) {
  return (
    <span className="avatar-wrap">
      <span className="avatar" style={{ ['--s' as string]: `${size}px` }}>
        {photo ? <RevealImage src={photo.thumb} alt="" loading="lazy" /> : initials(name)}
      </span>
      {online !== undefined ? <span className={cx('presence', online && 'is-online')} role="img" aria-label={online ? 'Online' : 'Offline'} /> : null}
    </span>
  );
}

export function Verified({ label = 'Verified' }: { label?: string }) {
  return (
    <span className="verified" title={label}>
      <Icon name="badge" title={label} />
    </span>
  );
}

export function Badge({ count }: { count: number }) {
  if (count <= 0) return null;
  return <span className="badge">{count > 9 ? '9+' : count}</span>;
}

/* ------------------------------------------------------------------ */
/* Tabs                                                                */
/* ------------------------------------------------------------------ */

export function useActivePill<T extends HTMLElement>(selection: string, enabled = true) {
  const nav = useRef<T>(null);
  const [theme] = useTheme();

  useLayoutEffect(() => {
    const root = nav.current;
    const pill = root?.querySelector<HTMLElement>('.nav__active-pill');
    const active = root?.querySelector<HTMLElement>('[aria-current="page"], [role="tab"][aria-selected="true"]');
    if (!root || !pill) return;

    if (!enabled || theme !== 'light' || !active) {
      delete root.dataset.pillReady;
      return;
    }

    const move = () => {
      if (!active.offsetWidth) {
        delete root.dataset.pillReady;
        return;
      }

      const left = `${active.offsetLeft}px`;
      const width = `${active.offsetWidth}px`;
      if (root.dataset.pillReady && (pill.style.left !== left || pill.style.width !== width) &&
        !window.matchMedia('(prefers-reduced-motion: reduce)').matches) {
        pill.animate(
          [{ scale: '1 1' }, { scale: '1.12 0.88', offset: 0.35 }, { scale: '1 1' }],
          { duration: 580, easing: 'ease-out' },
        );
      }

      Object.assign(pill.style, {
        left,
        top: `${active.offsetTop}px`,
        width,
        height: `${active.offsetHeight}px`,
      });
      root.dataset.pillReady = 'true';
    };

    move();
    const observer = new ResizeObserver(move);
    observer.observe(root);
    root.querySelectorAll('a, [role="tab"]').forEach(link => observer.observe(link));
    return () => observer.disconnect();
  }, [selection, enabled, theme]);

  return nav;
}

export function Tabs<T extends string>({ value, onChange, items, label }: { value: T; onChange: (v: T) => void; items: Array<{ id: T; label: string; icon?: IconName }>; label: string }) {
  const tabsRef = useActivePill<HTMLDivElement>(value);
  return (
    <div ref={tabsRef} className="tabs" role="tablist" aria-label={label}>
      <span className="nav__active-pill" aria-hidden="true" />
      {items.map((it) => (
        <button key={it.id} type="button" role="tab" id={`tab-${it.id}`} aria-selected={value === it.id} aria-controls={`panel-${it.id}`} className="tab" onClick={() => onChange(it.id)}>
          {it.icon ? <Icon name={it.icon} /> : null}
          <span>{it.label}</span>
        </button>
      ))}
    </div>
  );
}

/* ------------------------------------------------------------------ */
/* Overlay: modal + menu                                               */
/* ------------------------------------------------------------------ */

const FOCUSABLE = 'a[href],button:not([disabled]),input:not([disabled]),select:not([disabled]),textarea:not([disabled]),[tabindex]:not([tabindex="-1"])';

export function Modal({ open, onClose, title, description, children, actions, wide }: { open: boolean; onClose: () => void; title: string; description?: string; children?: ReactNode; actions?: ReactNode; wide?: boolean }) {
  const ref = useRef<HTMLDivElement>(null);
  const titleId = useId();

  useEffect(() => {
    if (!open) return;
    const previous = document.activeElement as HTMLElement | null;
    const scrollY = window.scrollY;
    const { overflow } = document.body.style;
    document.body.style.overflow = 'hidden';

    const node = ref.current;
    const first = node?.querySelector<HTMLElement>('[data-autofocus]') ?? node?.querySelector<HTMLElement>(FOCUSABLE);
    first?.focus();

    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        e.stopPropagation();
        onClose();
      } else if (e.key === 'Tab' && node) {
        const items = [...node.querySelectorAll<HTMLElement>(FOCUSABLE)];
        if (!items.length) return;
        const a = items[0]!;
        const z = items[items.length - 1]!;
        if (e.shiftKey && document.activeElement === a) {
          e.preventDefault();
          z.focus();
        } else if (!e.shiftKey && document.activeElement === z) {
          e.preventDefault();
          a.focus();
        }
      }
    };
    document.addEventListener('keydown', onKey);
    return () => {
      document.removeEventListener('keydown', onKey);
      document.body.style.overflow = overflow;
      window.scrollTo({ top: scrollY });
      previous?.focus?.();
    };
  }, [open, onClose]);

  if (!open) return null;
  return createPortal(
    <div className="scrim" onMouseDown={(e) => e.target === e.currentTarget && onClose()}>
      <div ref={ref} className={cx('modal glass glass--solid', wide && 'modal--wide')} role="dialog" aria-modal="true" aria-labelledby={titleId}>
        <div className="modal__head">
          <div>
            <h2 className="modal__title" id={titleId}>
              {title}
            </h2>
            {description ? <p className="modal__desc">{description}</p> : null}
          </div>
          <IconButton icon="x" label="Close" onClick={onClose} />
        </div>
        {children}
        {actions ? <div className="modal__actions">{actions}</div> : null}
      </div>
    </div>,
    document.body,
  );
}

const MenuCtx = createContext<() => void>(() => undefined);

export function Menu({ trigger, children, align = 'right', label }: { trigger: (p: { open: boolean; toggle: () => void; props: { 'aria-haspopup': 'menu'; 'aria-expanded': boolean } }) => ReactNode; children: ReactNode; align?: 'left' | 'right'; label: string }) {
  const [open, setOpen] = useState(false);
  const wrap = useRef<HTMLDivElement>(null);
  const close = useCallback(() => setOpen(false), []);

  useEffect(() => {
    if (!open) return;
    const onDown = (e: MouseEvent) => !wrap.current?.contains(e.target as Node) && setOpen(false);
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && setOpen(false);
    document.addEventListener('mousedown', onDown);
    document.addEventListener('keydown', onKey);
    return () => {
      document.removeEventListener('mousedown', onDown);
      document.removeEventListener('keydown', onKey);
    };
  }, [open]);

  return (
    <div ref={wrap} style={{ position: 'relative' }}>
      {trigger({ open, toggle: () => setOpen((o) => !o), props: { 'aria-haspopup': 'menu', 'aria-expanded': open } })}
      {open ? (
        <MenuCtx.Provider value={close}>
          <div className="menu glass glass--solid" role="menu" aria-label={label} style={{ top: 'calc(100% + 8px)', [align]: 0 }}>
            {children}
          </div>
        </MenuCtx.Provider>
      ) : null}
    </div>
  );
}

export function MenuItem({ icon, children, onClick, danger }: { icon?: IconName; children: ReactNode; onClick: () => void; danger?: boolean }) {
  const close = useContext(MenuCtx);
  return (
    <button type="button" role="menuitem" className={cx('menu__item', danger && 'menu__item--danger')} onClick={() => { close(); onClick(); }}>
      {icon ? <Icon name={icon} /> : null}
      {children}
    </button>
  );
}
export const MenuSep = () => <div className="menu__sep" role="separator" />;

/* ------------------------------------------------------------------ */
/* Feedback                                                            */
/* ------------------------------------------------------------------ */

export function Spinner({ label = 'Loading' }: { label?: string }) {
  return (
    <div className="spinner" role="status" aria-label={label}>
      <span className="spinner__dot spinner__dot--a" aria-hidden="true" />
      <span className="spinner__dot spinner__dot--b" aria-hidden="true" />
    </div>
  );
}

export function Empty({ art, title, children, action }: { art?: ReactNode; title: string; children?: ReactNode; action?: ReactNode }) {
  return (
    <div className="empty">
      {art ? (
        <div className="empty__art" aria-hidden="true">
          {art}
        </div>
      ) : null}
      <h2>{title}</h2>
      {children ? <p>{children}</p> : null}
      {action}
    </div>
  );
}



