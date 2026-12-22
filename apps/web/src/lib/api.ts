import type {
  ChatSendPayload,
  DiscoverPage,
  IceConfig,
  LoginInput,
  MeDTO,
  MessageDTO,
  MessagePage,
  NotificationList,
  PairDTO,
  PairRequestDTO,
  ProfileDTO,
  ProfileUpdateInput,
  RegisterInput,
  ReportReason,
  UploadKind,
  UploadSignature,
  UserLite,
} from '@f2s/shared';

const BASE = import.meta.env.VITE_WEB_API_SAME_ORIGIN === 'true' ? '' : (import.meta.env.VITE_API_URL ?? '').replace(/\/$/, '');

export class ApiError extends Error {
  constructor(
    message: string,
    readonly status: number,
    readonly code: string,
  ) {
    super(message);
    this.name = 'ApiError';
  }
}

let onSessionExpired: (() => void) | null = null;
/** AuthProvider registers this so an expired session clears the signed-in user. */
export const setSessionExpiredHandler = (fn: (() => void) | null) => {
  onSessionExpired = fn;
};

export const SESSION_REFRESH_INTERVAL_MS = 10 * 60_000;
type RefreshResult = 'refreshed' | 'expired' | 'unavailable';
let refreshing: Promise<RefreshResult> | null = null;
let lastRefresh = 0;

/** Timer, tab resume, and 401 recovery share the same refresh request. */
export function refreshSession(proactive = false): Promise<RefreshResult> {
  if (refreshing) return refreshing;
  if (proactive && Date.now() - lastRefresh < SESSION_REFRESH_INTERVAL_MS) return Promise.resolve('refreshed');

  const rotate = async (): Promise<RefreshResult> => {
    const res = await fetch(`${BASE}/api/auth/refresh`, { method: 'POST', credentials: 'include' });
    if (res.ok) {
      lastRefresh = Date.now();
      return 'refreshed';
    }
    return res.status === 401 ? 'expired' : 'unavailable';
  };

  // A refresh rotates cookies shared by all tabs on this origin.
  const pending = Promise.resolve(navigator.locks ? navigator.locks.request('f2s-auth-refresh', rotate) : rotate())
    .catch((): RefreshResult => 'unavailable')
    .finally(() => {
      refreshing = null;
    });
  refreshing = pending;
  return pending;
}

/**
 * Public Google client id: the build-time value when one was provided, otherwise the API's.
 * A client id is not a secret — the client secret never leaves the server.
 */
export async function googleClientId(): Promise<string | null> {
  const built = import.meta.env.VITE_GOOGLE_CLIENT_ID?.trim();
  if (built) return built;
  try {
    const res = await fetch(`${BASE}/api/auth/google/config`, { credentials: 'omit' });
    if (!res.ok) return null;
    const body = (await res.json()) as { clientId?: string | null };
    return body.clientId?.trim() || null;
  } catch {
    return null;
  }
}

async function send(method: string, path: string, body?: unknown): Promise<Response> {
  return fetch(`${BASE}/api${path}`, {
    method,
    credentials: 'include',
    headers: body === undefined ? undefined : { 'Content-Type': 'application/json' },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
}

const NO_REFRESH_PATHS = new Set([
  '/auth/login',
  '/auth/register',
  '/auth/verify-email',
  '/auth/resend-verification',
  '/auth/google',
  '/auth/refresh',
  '/auth/logout',
]);

async function request<T>(method: string, path: string, body?: unknown): Promise<T> {
  let res: Response;
  try {
    if (path === '/auth/logout') await refreshing;
    res = await send(method, path, body);
    if (res.status === 401 && !NO_REFRESH_PATHS.has(path)) {
      const result = await refreshSession();
      if (result === 'refreshed') res = await send(method, path, body);
      else if (result === 'expired') onSessionExpired?.();
      else throw new ApiError('Could not refresh your session. Please try again.', 503, 'REFRESH_UNAVAILABLE');
    }
  } catch (err) {
    if (err instanceof ApiError) throw err;
    throw new ApiError('Cannot reach Pairzee. Check your connection and try again.', 0, 'NETWORK');
  }
  const text = await res.text();
  let json: unknown = null;
  if (text) {
    try {
      json = JSON.parse(text) as unknown;
    } catch {
      if (!res.ok) throw new ApiError(`Server error (${res.status}). Please try again.`, res.status, 'SERVER_ERROR');
    }
  }
  if (!res.ok) {
    const err = (json as { error?: { message?: string; code?: string } } | null)?.error;
    throw new ApiError(err?.message ?? 'Something went wrong. Please try again.', res.status, err?.code ?? 'ERROR');
  }
  return json as T;
}

const get = <T>(p: string) => request<T>('GET', p);
const post = <T>(p: string, b?: unknown) => request<T>('POST', p, b ?? {});
const put = <T>(p: string, b?: unknown) => request<T>('PUT', p, b);
const patch = <T>(p: string, b?: unknown) => request<T>('PATCH', p, b);
const del = <T>(p: string) => request<T>('DELETE', p);

export interface DiscoverParams {
  gender: string[];
  interests: string[];
  ageMin: number;
  ageMax: number;
  distance: number | null;
  online: boolean;
  verified: boolean;
  cursor?: string | null;
}

function discoverQuery(p: DiscoverParams): string {
  const q = new URLSearchParams();
  if (p.gender.length) q.set('gender', p.gender.join(','));
  if (p.interests.length) q.set('interests', p.interests.join(','));
  q.set('ageMin', String(p.ageMin));
  q.set('ageMax', String(p.ageMax));
  if (p.distance) q.set('distance', String(p.distance));
  if (p.online) q.set('online', 'true');
  if (p.verified) q.set('verified', 'true');
  if (p.cursor) q.set('cursor', p.cursor);
  q.set('limit', '12');
  return q.toString();
}

type Ok = { ok: true };

export const endpoints = {
  /* auth */
  me: () => get<{ user: MeDTO }>('/auth/me'),
  login: (b: LoginInput) => post<{ user: MeDTO }>('/auth/login', b),
  register: (b: RegisterInput) =>
    post<{ user?: MeDTO; requiresVerification?: boolean; email?: string; message?: string }>('/auth/register', b),
  verifyEmail: (b: { email?: string; code?: string; token?: string }) => post<{ user: MeDTO }>('/auth/verify-email', b),
  resendVerification: (email: string) => post<{ ok: true; message: string }>('/auth/resend-verification', { email }),
  forgotPassword: (email: string) => post<{ ok: true; message: string }>('/auth/forgot-password', { email }),
  resetPassword: (b: { token: string; password: string }) =>
    post<{ ok: true; message: string }>('/auth/reset-password', b),
  google: (b: { credential?: string; code?: string; redirect_uri?: string }, ref?: string) =>
    post<{ user: MeDTO }>('/auth/google', { ...b, ref }),
  logout: () => post<Ok>('/auth/logout'),
  deleteAccount: (b: { confirm: 'DELETE'; password?: string }) => post<Ok>('/auth/delete-account', b),
  socketToken: () => get<{ token: string }>('/auth/socket-token'),

  /* profile */
  saveProfile: (b: ProfileUpdateInput) => put<{ user: MeDTO }>('/profile', b),
  setMood: (mood: string | null) => patch<{ user: MeDTO }>('/profile/mood', { mood }),
  setSettings: (b: { dnd: boolean }) => patch<{ user: MeDTO }>('/profile/settings', b),
  invite: () => get<{ code: string; url: string; joined: number }>('/profile/invite'),
  submitVerification: (publicId: string) => post<{ user: MeDTO }>('/profile/verification', { publicId }),
  signUpload: (kind: UploadKind) => post<UploadSignature>('/uploads/sign', { kind }),

  /* discover */
  discover: (p: DiscoverParams) => get<DiscoverPage>(`/discover?${discoverQuery(p)}`),
  daily: () => get<{ profile: ProfileDTO | null }>('/discover/daily'),
  swipe: (userId: string, action: 'skip' | 'wave' | 'heart') => post<Ok>('/discover/swipe', { userId, action }),
  undoSkip: () => post<{ profile: ProfileDTO | null }>('/discover/undo'),

  /* pairing */
  pairCurrent: () => get<{ pair: PairDTO | null }>('/pairs/current'),
  endPair: () => del<Ok>('/pairs/current'),
  requests: () => get<{ items: PairRequestDTO[] }>('/pairs/requests'),
  sendRequest: (to: string, message?: string) =>
    post<{ paired: boolean; pair?: PairDTO; requestId?: string }>('/pairs/requests', { to, message }),
  acceptRequest: (id: string) => post<{ pair: PairDTO }>(`/pairs/requests/${id}/accept`),
  declineRequest: (id: string) => post<Ok>(`/pairs/requests/${id}/decline`),
  cancelRequest: (id: string) => del<Ok>(`/pairs/requests/${id}`),

  /* notifications */
  notifications: () => get<NotificationList>('/notifications?limit=40'),
  markRead: (ids?: string[]) => post<Ok>('/notifications/read', ids ? { ids } : {}),
  clearNotifications: () => del<Ok>('/notifications'),

  /* chat */
  history: (before?: string) => get<MessagePage>(`/chat/messages?limit=${before ? 30 : 2}${before ? `&before=${before}` : ''}`),
  sendMessage: (b: ChatSendPayload) => post<{ message: MessageDTO }>('/chat/messages', b),
  markChatRead: () => post<Ok>('/chat/read'),

  /* safety */
  report: (userId: string, reason: ReportReason, details?: string) => post<Ok>('/safety/report', { userId, reason, details }),
  block: (userId: string) => post<Ok>('/safety/block', { userId }),
  unblock: (userId: string) => del<Ok>(`/safety/block/${userId}`),
  blocks: () => get<{ items: UserLite[] }>('/safety/blocks'),

  /* push */
  pushKey: () => get<{ publicKey: string | null }>('/push/key'),
  pushSubscribe: (sub: unknown) => post<Ok>('/push/subscribe', sub),
  pushUnsubscribe: (endpoint: string) => post<Ok>('/push/unsubscribe', { endpoint }),

  /* realtime helpers */
  ice: () => get<IceConfig>('/calls/ice'),

  recordActivity: (page: string) => post<Ok>('/profile/activity', { page }),

  /* admin / moderation */
  adminAnalytics: () => get<{
    totalUsers: number;
    newUsers: number;
    liveUsers: number;
    activeToday: number;
    opens: number;
    day1: { eligible: number; returned: number };
    day7: { eligible: number; returned: number };
    users: Array<{
      id: string; name: string; joinedAt: string; lastSeenAt: string;
      lastPage: string; opens: number; recentOpens: string[]; live: boolean;
    }>;
  }>('/admin/analytics'),
  adminVerifications: () =>
    get<{
      items: Array<{
        user: UserLite;
        submittedAt: string | null;
        selfieUrl: string | null;
      }>;
    }>('/admin/verifications'),
  adminReviewVerification: (userId: string, approve: boolean) =>
    post<Ok>(`/admin/verifications/${userId}`, { approve }),
  adminReports: () =>
    get<{
      items: Array<{
        id: string;
        reason: string;
        details: string;
        createdAt: string;
        reporter: UserLite | null;
        target: (UserLite & { discoverable?: boolean }) | null;
      }>;
    }>('/admin/reports'),
  adminReviewReport: (id: string, hideTarget: boolean) =>
    post<Ok>(`/admin/reports/${id}/review`, { hideTarget }),
};
