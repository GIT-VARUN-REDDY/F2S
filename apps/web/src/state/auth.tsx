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
import type { LoginInput, MeDTO, RegisterInput } from '@twyne/shared';
import { ApiError, endpoints, setSessionExpiredHandler } from '../lib/api';

interface AuthApi {
  user: MeDTO | null;
  /** `loading` only until the first /auth/me answers. */
  status: 'loading' | 'ready';
  setUser: Dispatch<SetStateAction<MeDTO | null>>;
  login: (b: LoginInput) => Promise<MeDTO>;
  register: (b: RegisterInput) => Promise<{ user?: MeDTO; requiresVerification?: boolean; email?: string; message?: string }>;
  verifyEmail: (b: { email?: string; code?: string; token?: string }) => Promise<MeDTO>;
  resendVerification: (email: string) => Promise<{ ok: true; message: string }>;
  google: (credential: string) => Promise<MeDTO>;
  logout: () => Promise<void>;
  refresh: () => Promise<void>;
}

const Ctx = createContext<AuthApi | null>(null);

const REF_KEY = 'twyne-ref';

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

export function AuthProvider({ children }: { children: ReactNode }) {
  const [user, setUser] = useState<MeDTO | null>(null);
  const [status, setStatus] = useState<'loading' | 'ready'>('loading');

  const refresh = useCallback(async () => {
    try {
      setUser((await endpoints.me()).user);
    } catch (err) {
      if (err instanceof ApiError && err.status === 401) setUser(null);
    }
  }, []);

  useEffect(() => {
    void refresh().finally(() => setStatus('ready'));
    setSessionExpiredHandler(() => setUser(null));
    return () => setSessionExpiredHandler(null);
  }, [refresh]);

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
      google: async (credential) => {
        const { user: u } = await endpoints.google(credential, storedRef());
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
