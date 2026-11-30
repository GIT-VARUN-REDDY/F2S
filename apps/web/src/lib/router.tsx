import {
  useEffect,
  useSyncExternalStore,
  type AnchorHTMLAttributes,
  type MouseEvent,
  type ReactNode,
} from 'react';

/**
 * A deliberately small History-API router: path patterns with `:params`, a trailing `*`,
 * `<Link>`, and `navigate()`. Pairzee has a fixed, shallow route table, so this stays
 * smaller (and easier to audit) than pulling in a general-purpose router.
 */

const listeners = new Set<() => void>();
const notify = () => listeners.forEach((l) => l());
const snapshot = () => window.location.pathname + window.location.search;

if (typeof window !== 'undefined') {
  const st = window.history.state as { pairzeeIdx?: number } | null;
  if (typeof st?.pairzeeIdx !== 'number') {
    window.history.replaceState({ ...(st as Record<string, unknown> | null), pairzeeRoot: true, pairzeeIdx: 0 }, '');
  }
  window.addEventListener('popstate', notify);
}

export function navigate(to: string, opts: { replace?: boolean } = {}) {
  const url = new URL(to, window.location.origin);
  if (url.origin !== window.location.origin) {
    window.location.assign(to);
    return;
  }
  const next = url.pathname + url.search + url.hash;
  const samePage = url.pathname === window.location.pathname && url.search === window.location.search;
  if (!samePage || url.hash !== window.location.hash) {
    const cur = (window.history.state as Record<string, unknown> | null) ?? {};
    const state = opts.replace
      ? { ...cur, pairzeeIdx: typeof cur.pairzeeIdx === 'number' ? cur.pairzeeIdx : 0 }
      : { pairzeeIdx: (typeof cur.pairzeeIdx === 'number' ? cur.pairzeeIdx : 0) + 1 };
    window.history[opts.replace ? 'replaceState' : 'pushState'](state, '', next);
  }
  notify();
  requestAnimationFrame(() => {
    if (url.hash) {
      const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
      document.getElementById(url.hash.slice(1))?.scrollIntoView({ behavior: reduceMotion ? 'instant' : 'smooth', block: 'start' });
    }
    else if (!samePage) window.scrollTo({ top: 0 });
  });
}

function subscribe(cb: () => void) {
  listeners.add(cb);
  return () => void listeners.delete(cb);
}

export function useLocation() {
  const s = useSyncExternalStore(subscribe, snapshot, () => '/');
  const [pathname, search = ''] = s.split(/\?(.*)/s);
  return { pathname: pathname || '/', search: search ? `?${search}` : '' };
}

export const useNavigate = () => navigate;

export function useSearchParams() {
  const { search } = useLocation();
  return new URLSearchParams(search);
}

export interface Match {
  params: Record<string, string>;
}

/** `'/pair'`, `'/u/:id'`, `'/docs/*'` */
export function matchPath(pattern: string, pathname: string): Match | null {
  const p = pattern.split('/').filter(Boolean);
  const s = pathname.split('/').filter(Boolean);
  const params: Record<string, string> = {};
  for (let i = 0; i < p.length; i++) {
    const part = p[i]!;
    if (part === '*') return { params };
    if (s[i] === undefined) return null;
    if (part.startsWith(':')) params[part.slice(1)] = decodeURIComponent(s[i]!);
    else if (part !== s[i]) return null;
  }
  return p.length === s.length ? { params } : null;
}

export interface LinkProps extends Omit<AnchorHTMLAttributes<HTMLAnchorElement>, 'href'> {
  to: string;
  replace?: boolean;
}

export function Link({ to, replace, onClick, children, ...rest }: LinkProps) {
  const handle = (e: MouseEvent<HTMLAnchorElement>) => {
    onClick?.(e);
    if (e.defaultPrevented || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
    if (rest.target && rest.target !== '_self') return;
    e.preventDefault();
    navigate(to, { replace });
  };
  return (
    <a href={to} onClick={handle} {...rest}>
      {children}
    </a>
  );
}

export function Redirect({ to }: { to: string }): ReactNode {
  useEffect(() => navigate(to, { replace: true }), [to]);
  return null;
}
