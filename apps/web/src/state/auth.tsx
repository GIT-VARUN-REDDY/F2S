import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useState,
  type Dispatch,
  type ReactNode,
  type SetStateAction,
} from 'react';
import type { LoginInput, MeDTO, RegisterInput } from '@f2s/shared';
import { ApiError, endpoints, refreshSession, SESSION_REFRESH_INTERVAL_MS, setSessionExpiredHandler } from '../lib/api';

interface AuthApi {
  user: MeDTO | null;
  /** `loading` only until the first /auth/me answers. */
  status: 'loading' | 'ready';
  setUser: Dispatch<SetStateAction<MeDTO | null>>;
  login: (b: LoginInput) => Promise<MeDTO>;
  register: (b: RegisterInput) => Promise<{ user?: MeDTO; requiresVerification?: boolean; email?: string; message?: string }>;
  verifyEmail: (b: { email?: string; code?: string; token?: string }) => Promise<MeDTO>;
  resendVerification: (email: string) => Promise<{ ok: true; message: string }>;
  forgotPassword: (email: string) => Promise<{ ok: true; message: string }>;
  resetPassword: (b: { token: string; password: string }) => Promise<{ ok: true; message: string }>;
  google: (input: { credential?: string; code?: string; redirect_uri?: string }) => Promise<MeDTO>;
  logout: () => Promise<void>;
  refresh: () => Promise<void>;
}

const Ctx = createContext<AuthApi | null>(null);

const REF_KEY = 'pairzee-ref';

/** An invite code only matters on the first visit, so remember it across the signup flow. */
export function captureReferral() {
  try {
    const ref = new URLSearchParams(window.location.search).get('ref');
    if (ref && /^[\w-]{3,32}$/.test(ref)) sessionStorage.setItem(REF_KEY, ref);
  } catch {
    /* private mode */
  }
}
const storedRef = () => {
  try {
    return sessionStorage.getItem(REF_KEY) ?? undefined;
  } catch {
    return undefined;
  }
};

const CACHE_KEY = 'pairzee-me-cache';
function readCachedUser(): MeDTO | null {
  try {
    const raw = localStorage.getItem(CACHE_KEY);
    return raw ? (JSON.parse(raw) as MeDTO) : null;
  } catch {
    return null;
  }
}
function writeCachedUser(u: MeDTO | null) {
  try {
    if (u) localStorage.setItem(CACHE_KEY, JSON.stringify(u));
    else localStorage.removeItem(CACHE_KEY);
  } catch {
    /* private mode */
  }
}

export function AuthProvider({ children }: { children: ReactNode }) {
  const [user, setUserState] = useState<MeDTO | null>(() => readCachedUser());
  const [status, setStatus] = useState<'loading' | 'ready'>(() => (readCachedUser() ? 'ready' : 'loading'));

  const setUser: Dispatch<SetStateAction<MeDTO | null>> = useCallback((next) => {
    setUserState((prev) => {
      const resolved = typeof next === 'function' ? next(prev) : next;
      writeCachedUser(resolved);
      return resolved;
    });
  }, []);

  const refresh = useCallback(async () => {
    try {
      setUser((await endpoints.me()).user);
    } catch (err) {
      if (err instanceof ApiError && err.status === 401) setUser(null);
    }
  }, [setUser]);

  useEffect(() => {
    void refresh().finally(() => setStatus('ready'));
    setSessionExpiredHandler(() => setUser(null));
    return () => setSessionExpiredHandler(null);
  }, [refresh, setUser]);

  const userId = user?.id;
  useEffect(() => {
    if (!userId || status !== 'ready') return;
    let lastAttempt = Date.now();
    const keepAlive = () => {
      if (document.visibilityState !== 'visible' || Date.now() - lastAttempt < SESSION_REFRESH_INTERVAL_MS) return;
      lastAttempt = Date.now();
      // Keep the current UI on a transient failure. The next protected request
      // confirms expiry and can still succeed if the existing access token is valid.
      void refreshSession(true);
    };
    const timer = window.setInterval(keepAlive, 60_000);
    document.addEventListener('visibilitychange', keepAlive);
    window.addEventListener('focus', keepAlive);
    window.addEventListener('online', keepAlive);
    return () => {
      window.clearInterval(timer);
      document.removeEventListener('visibilitychange', keepAlive);
      window.removeEventListener('focus', keepAlive);
      window.removeEventListener('online', keepAlive);
    };
  }, [userId, status]);

  const api = useMemo<AuthApi>(
    () => ({
      user,
      status,
      setUser,
      refresh,
      login: async (b) => {
        const { user: u } = await endpoints.login(b);
        setUser(u);
        return u;
      },
      register: async (b) => {
        const res = await endpoints.register({ ...b, ref: b.ref ?? storedRef() });
        if (res.user) setUser(res.user);
        return res;
      },
      verifyEmail: async (b) => {
        const { user: u } = await endpoints.verifyEmail(b);
        setUser(u);
        return u;
      },
      resendVerification: (email) => endpoints.resendVerification(email),
      forgotPassword: (email) => endpoints.forgotPassword(email),
      resetPassword: (b) => endpoints.resetPassword(b),
      google: async (input) => {
        const { user: u } = await endpoints.google(input, storedRef());
        setUser(u);
        return u;
      },
      logout: async () => {
        await endpoints.logout().catch(() => undefined);
        setUser(null);
      },
    }),
    [user, status, refresh],
  );

  return <Ctx.Provider value={api}>{children}</Ctx.Provider>;
}

export function useAuth(): AuthApi {
  const v = useContext(Ctx);
  if (!v) throw new Error('useAuth must be used inside <AuthProvider>');
  return v;
}
