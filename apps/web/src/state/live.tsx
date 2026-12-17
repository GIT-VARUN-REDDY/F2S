import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useRef,
  useState,
  type ReactNode,
} from 'react';
import {
  GAME_META,
  type GameInviteDTO,
  type MessageDTO,
  type MoodId,
  type NotificationDTO,
  type PairDTO,
  type PairRequestDTO,
} from '@f2s/shared';
import { ApiError, endpoints } from '../lib/api';
import { notificationText } from '../lib/notifText';
import { navigate } from '../lib/router';
import { chime } from '../lib/sound';
import { createApiSocket, type ApiSocket } from '../lib/socket';
import { useAuth } from './auth';
import { EMPTY_CHAT, useChat, type ChatApi } from './chat';
import { IDLE_CALL, useCall, type CallApi } from './call';
import { useToast } from './toast';

export interface Burst {
  id: string;
  emoji: string;
  from: string;
}

export interface LiveApi {
  socket: ApiSocket | null;
  connected: boolean;
  /** False until the first pair/requests/notifications load has settled. */
  ready: boolean;
  pair: PairDTO | null;
  incoming: PairRequestDTO[];
  outgoing: PairRequestDTO[];
  notifications: NotificationDTO[];
  unread: number;
  bursts: Burst[];
  chatOpen: boolean;
  bellOpen: boolean;
  setChatOpen: (open: boolean) => void;
  setBellOpen: (open: boolean) => void;
  sendRequest: (to: string, message?: string) => Promise<{ paired: boolean }>;
  acceptRequest: (id: string) => Promise<void>;
  declineRequest: (id: string) => Promise<void>;
  cancelRequest: (id: string) => Promise<void>;
  endPair: () => Promise<void>;
  markNotificationsRead: (ids?: string[]) => Promise<void>;
  clearNotifications: () => Promise<void>;
  sendBurst: (emoji: string) => void;
  setDnd: (on: boolean) => Promise<void>;
  refreshPair: () => Promise<void>;
}

const noop = async () => undefined;
const IDLE_LIVE: LiveApi = {
  socket: null,
  connected: false,
  ready: false,
  pair: null,
  incoming: [],
  outgoing: [],
  notifications: [],
  unread: 0,
  bursts: [],
  chatOpen: false,
  bellOpen: false,
  setChatOpen: () => undefined,
  setBellOpen: () => undefined,
  sendRequest: async () => ({ paired: false }),
  acceptRequest: noop,
  declineRequest: noop,
  cancelRequest: noop,
  endPair: noop,
  markNotificationsRead: noop,
  clearNotifications: noop,
  sendBurst: () => undefined,
  setDnd: noop,
  refreshPair: noop,
};

const LiveCtx = createContext<LiveApi>(IDLE_LIVE);
const ChatCtx = createContext<ChatApi>(EMPTY_CHAT);
const CallCtx = createContext<CallApi>(IDLE_CALL);

export const useLive = () => useContext(LiveCtx);
export const useChatState = () => useContext(ChatCtx);
export const useCallState = () => useContext(CallCtx);

const messagePreview = (m: MessageDTO) => (m.kind === 'image' ? 'sent a photo' : m.kind === 'voice' ? 'sent a voice note' : m.text);

export function LiveProvider({ children }: { children: ReactNode }) {
  const { user, setUser } = useAuth();
  const toast = useToast();

  const [socket, setSocket] = useState<ApiSocket | null>(null);
  const [connected, setConnected] = useState(false);
  const [ready, setReady] = useState(false);
  const [pair, setPair] = useState<PairDTO | null>(null);
  const [incoming, setIncoming] = useState<PairRequestDTO[]>([]);
  const [outgoing, setOutgoing] = useState<PairRequestDTO[]>([]);
  const [notifications, setNotifications] = useState<NotificationDTO[]>([]);
  const [bursts, setBursts] = useState<Burst[]>([]);
  const [chatOpen, setChatOpen] = useState(false);
  const [bellOpen, setBellOpen] = useState(false);

  /* refs let long-lived socket handlers read the latest values without re-subscribing */
  const userRef = useRef(user);
  userRef.current = user;
  const pairRef = useRef(pair);
  pairRef.current = pair;
  const chatOpenRef = useRef(chatOpen);
  chatOpenRef.current = chatOpen;

  const active = !!user?.onboarded;
  const uid = user?.id;

  const quiet = useCallback(() => !!userRef.current?.settings.dnd, []);

  const syncPairId = useCallback(
    (id: string | null) => setUser((u) => (u && u.pairId !== id ? { ...u, pairId: id } : u)),
    [setUser],
  );
  const applyPair = useCallback(
    (p: PairDTO | null) => {
      setPair(p);
      syncPairId(p?.id ?? null);
    },
    [syncPairId],
  );
  const applyRequests = useCallback((items: PairRequestDTO[]) => {
    setIncoming(items.filter((r) => r.direction === 'incoming'));
    setOutgoing(items.filter((r) => r.direction === 'outgoing'));
  }, []);
  const refreshRequests = useCallback(
    () =>
      endpoints
        .requests()
        .then((r) => applyRequests(r.items))
        .catch(() => undefined),
    [applyRequests],
  );

  /** Everything that could have changed while we were offline. */
  const resync = useCallback(async () => {
    const [p, r, n] = await Promise.allSettled([endpoints.pairCurrent(), endpoints.requests(), endpoints.notifications()]);
    if (p.status === 'fulfilled') applyPair(p.value.pair);
    if (r.status === 'fulfilled') applyRequests(r.value.items);
    if (n.status === 'fulfilled') setNotifications(n.value.items);
  }, [applyPair, applyRequests]);

  useEffect(() => {
    if (!active || connected) return;
    const t = window.setInterval(() => {
      if (document.visibilityState === 'visible') void resync();
    }, 3000);
    return () => window.clearInterval(t);
  }, [active, connected, resync]);

  /* ---- connection lifecycle: one socket per signed-in, onboarded user ---- */
  useEffect(() => {
    if (!active) {
      setSocket(null);
      setConnected(false);
      setReady(false);
      setPair(null);
      setIncoming([]);
      setOutgoing([]);
      setNotifications([]);
      setBursts([]);
      setChatOpen(false);
      setBellOpen(false);
      return;
    }
    const s = createApiSocket();
    setSocket(s);
    const up = () => setConnected(true);
    const down = () => setConnected(false);
    const again = () => void resync();
    s.on('connect', up);
    s.on('disconnect', down);
    s.io.on('reconnect', again);
    let cancelled = false;
    void resync().finally(() => !cancelled && setReady(true));
    return () => {
      cancelled = true;
      s.io.off('reconnect', again);
      s.removeAllListeners();
      s.disconnect();
      setSocket(null);
      setConnected(false);
    };
  }, [active, uid, resync]);

  /* ---- presence heartbeat: only while the tab is visible ---- */
  useEffect(() => {
    if (!socket) return;
    const ping = () => {
      if (document.visibilityState === 'visible' && socket.connected) socket.emit('presence:ping');
    };
    ping();
    socket.on('connect', ping);
    const timer = window.setInterval(ping, 30_000);
    document.addEventListener('visibilitychange', ping);
    return () => {
      socket.off('connect', ping);
      window.clearInterval(timer);
      document.removeEventListener('visibilitychange', ping);
    };
  }, [socket]);

  /* ---- server events ---- */
  useEffect(() => {
    if (!socket) return;

    const onNotification = (n: NotificationDTO) => {
      setNotifications((l) => [n, ...l.filter((x) => x.id !== n.id)].slice(0, 60));
      if (n.type === 'pair_request') void refreshRequests();
      // pair_accepted and unpaired are announced by pair:started / pair:ended, so only the bell gets them
      if (n.type === 'pair_accepted' || n.type === 'unpaired' || quiet()) return;
      chime();
      toast.show(notificationText(n), {
        action: n.type === 'pair_request' ? { label: 'View', onClick: () => setBellOpen(true) } : undefined,
      });
    };

    const onStarted = (p: PairDTO) => {
      const isNew = pairRef.current?.id !== p.id;
      applyPair(p);
      setIncoming((l) => l.filter((r) => r.user.id !== p.partner.id));
      setOutgoing((l) => l.filter((r) => r.user.id !== p.partner.id));
      if (isNew && !quiet()) {
        chime();
        toast.show(`You're paired with ${p.partner.name}`, {
          tone: 'success',
          action: { label: 'Open Pair Space', onClick: () => navigate('/pair') },
        });
      }
    };

    const onEnded = () => {
      const had = !!pairRef.current;
      applyPair(null);
      setChatOpen(false);
      if (had) toast.show('Your pair has ended.');
    };

    const onStats = (stats: PairDTO['stats']) => setPair((p) => (p ? { ...p, stats } : p));

    const onPresence = (e: { userId: string; online: boolean }) =>
      setPair((p) => (p && p.partner.id === e.userId ? { ...p, partner: { ...p.partner, online: e.online } } : p));

    const onMood = (e: { userId: string; mood: MoodId | null }) =>
      setPair((p) => (p && p.partner.id === e.userId ? { ...p, partner: { ...p.partner, mood: e.mood } } : p));

    const onBurst = (b: Burst) => {
      setBursts((l) => (l.some((x) => x.id === b.id) ? l : [...l, b].slice(-24)));
      window.setTimeout(() => setBursts((l) => l.filter((x) => x.id !== b.id)), 3400);
    };

    const onInvite = (inv: GameInviteDTO) => {
      if (inv.by === userRef.current?.id || quiet() ||
          !Object.prototype.hasOwnProperty.call(GAME_META, inv.game)) return;
      chime();
      toast.show(`${pairRef.current?.partner.name ?? 'Your pair'} invited you to play ${GAME_META[inv.game].label}`, {
        action: {
          label: 'Play now',
          onClick: () => {
            navigate('/pair?tab=games');
            socket.emit('game:respond', { accept: true }, (res: { ok: boolean; error?: string }) => {
              if (res && !res.ok && res.error) toast.error(res.error);
            });
          },
        },
      });
    };

    const onMessage = (m: MessageDTO) => {
      if (m.senderId === userRef.current?.id || m.kind === 'system' || m.kind === 'game_invite') return;
      if (chatOpenRef.current && document.visibilityState === 'visible') return;
      if (quiet()) return;
      chime();
      toast.show(`${pairRef.current?.partner.name ?? 'Your pair'}: ${messagePreview(m).slice(0, 90)}`, {
        action: { label: 'Reply', onClick: () => setChatOpen(true) },
      });
    };

    socket.on('notification:new', onNotification);
    socket.on('pair:started', onStarted);
    socket.on('pair:ended', onEnded);
    socket.on('pair:stats', onStats);
    socket.on('presence:update', onPresence);
    socket.on('partner:mood', onMood);
    socket.on('emoji:burst', onBurst);
    socket.on('game:invite', onInvite);
    socket.on('chat:message', onMessage);
    return () => {
      socket.off('notification:new', onNotification);
      socket.off('pair:started', onStarted);
      socket.off('pair:ended', onEnded);
      socket.off('pair:stats', onStats);
      socket.off('presence:update', onPresence);
      socket.off('partner:mood', onMood);
      socket.off('emoji:burst', onBurst);
      socket.off('game:invite', onInvite);
      socket.off('chat:message', onMessage);
    };
  }, [socket, applyPair, refreshRequests, quiet, toast]);

  /* ---- chat & calls ---- */
  const chat = useChat(socket, pair, user?.id, toast.error);
  const notifyCall = useCallback((message: string, tone: 'info' | 'error' = 'info') => toast.show(message, { tone }), [toast]);
  const call = useCall(socket, !!pair, notifyCall);

  useEffect(() => {
    if (!pair) setChatOpen(false);
  }, [pair]);

  const { markRead, messages } = chat;
  useEffect(() => {
    if (chatOpen && document.visibilityState === 'visible') markRead();
  }, [chatOpen, messages.length, markRead]);
  useEffect(() => {
    const onVisible = () => {
      if (chatOpenRef.current && document.visibilityState === 'visible') markRead();
    };
    document.addEventListener('visibilitychange', onVisible);
    return () => document.removeEventListener('visibilitychange', onVisible);
  }, [markRead]);

  /* ---- actions ---- */
  const sendRequest = useCallback<LiveApi['sendRequest']>(
    async (to, message) => {
      const res = await endpoints.sendRequest(to, message);
      if (res.paired && res.pair) applyPair(res.pair);
      else void refreshRequests();
      return { paired: res.paired };
    },
    [applyPair, refreshRequests],
  );

  const acceptRequest = useCallback<LiveApi['acceptRequest']>(
    async (id) => {
      const { pair: p } = await endpoints.acceptRequest(id);
      applyPair(p);
      setIncoming((l) => l.filter((r) => r.id !== id));
    },
    [applyPair],
  );

  const declineRequest = useCallback<LiveApi['declineRequest']>(async (id) => {
    await endpoints.declineRequest(id);
    setIncoming((l) => l.filter((r) => r.id !== id));
  }, []);

  const cancelRequest = useCallback<LiveApi['cancelRequest']>(async (id) => {
    await endpoints.cancelRequest(id);
    setOutgoing((l) => l.filter((r) => r.id !== id));
  }, []);

  const endPair = useCallback<LiveApi['endPair']>(async () => {
    try {
      await endpoints.endPair();
    } catch (err) {
      // "not paired" means it already ended (the other person, a block, or another device): same outcome
      if (!(err instanceof ApiError && err.status === 404)) throw err;
    }
    applyPair(null);
    setChatOpen(false);
  }, [applyPair]);

  const markNotificationsRead = useCallback<LiveApi['markNotificationsRead']>(async (ids) => {
    const now = new Date().toISOString();
    setNotifications((l) => l.map((n) => (!n.readAt && (!ids || ids.includes(n.id)) ? { ...n, readAt: now } : n)));
    await endpoints.markRead(ids).catch(() => undefined);
  }, []);

  const clearNotifications = useCallback<LiveApi['clearNotifications']>(async () => {
    setNotifications([]);
    await endpoints.clearNotifications().catch(() => undefined);
  }, []);

  const sendBurst = useCallback((emoji: string) => socket?.emit('emoji:send', { emoji }), [socket]);

  const setDnd = useCallback<LiveApi['setDnd']>(
    async (on) => {
      const { user: next } = await endpoints.setSettings({ dnd: on });
      setUser(next);
    },
    [setUser],
  );

  const refreshPair = useCallback<LiveApi['refreshPair']>(async () => {
    await endpoints
      .pairCurrent()
      .then((r) => applyPair(r.pair))
      .catch(() => undefined);
  }, [applyPair]);

  const unread = useMemo(() => notifications.filter((n) => !n.readAt).length, [notifications]);

  const live = useMemo<LiveApi>(
    () => ({
      socket,
      connected,
      ready,
      pair,
      incoming,
      outgoing,
      notifications,
      unread,
      bursts,
      chatOpen,
      bellOpen,
      setChatOpen,
      setBellOpen,
      sendRequest,
      acceptRequest,
      declineRequest,
      cancelRequest,
      endPair,
      markNotificationsRead,
      clearNotifications,
      sendBurst,
      setDnd,
      refreshPair,
    }),
    [
      socket,
      connected,
      ready,
      pair,
      incoming,
      outgoing,
      notifications,
      unread,
      bursts,
      chatOpen,
      bellOpen,
      sendRequest,
      acceptRequest,
      declineRequest,
      cancelRequest,
      endPair,
      markNotificationsRead,
      clearNotifications,
      sendBurst,
      setDnd,
      refreshPair,
    ],
  );

  return (
    <LiveCtx.Provider value={live}>
      <ChatCtx.Provider value={chat}>
        <CallCtx.Provider value={call}>{children}</CallCtx.Provider>
      </ChatCtx.Provider>
    </LiveCtx.Provider>
  );
}
