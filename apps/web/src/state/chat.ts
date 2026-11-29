import { useCallback, useEffect, useRef, useState } from 'react';
import type { ChatSendPayload, MessageDTO, PairDTO, ReplyRef } from '@f2s/shared';
import { endpoints } from '../lib/api';
import { uid } from '../lib/format';
import { prepareImage, uploadToCloudinary } from '../lib/cloudinary';
import { ask, type ApiSocket } from '../lib/socket';

export interface ChatApi {
  messages: MessageDTO[];
  hasMore: boolean;
  loading: boolean;
  unread: number;
  partnerTyping: boolean;
  /** clientIds currently in flight. */
  pending: ReadonlySet<string>;
  /** clientIds that failed; the UI offers a retry. */
  failed: ReadonlySet<string>;
  sendText: (text: string, replyTo?: ReplyRef | null) => void;
  sendSticker: (id: string, replyTo?: ReplyRef | null) => void;
  sendGif: (url: string, replyTo?: ReplyRef | null) => void;
  sendImage: (file: File, replyTo?: ReplyRef | null) => Promise<void>;
  sendVoice: (blob: Blob, seconds: number, replyTo?: ReplyRef | null) => Promise<void>;
  editMessage: (id: string, text: string) => void;
  deleteMessage: (id: string) => void;
  reactMessage: (id: string, emoji: string) => void;
  retry: (clientId: string) => void;
  loadOlder: () => Promise<void>;
  setTyping: (typing: boolean) => void;
  markRead: () => void;
  reset: () => void;
}

export const EMPTY_CHAT: ChatApi = {
  messages: [],
  hasMore: false,
  loading: false,
  unread: 0,
  partnerTyping: false,
  pending: new Set(),
  failed: new Set(),
  sendText: () => undefined,
  sendSticker: () => undefined,
  sendGif: () => undefined,
  sendImage: async () => undefined,
  sendVoice: async () => undefined,
  editMessage: () => undefined,
  deleteMessage: () => undefined,
  reactMessage: () => undefined,
  retry: () => undefined,
  loadOlder: async () => undefined,
  setTyping: () => undefined,
  markRead: () => undefined,
  reset: () => undefined,
};

const isLocal = (id: string) => id.startsWith('local-');
const MAX_LOCAL_CHATS = 200;
const chatKey = (pairId: string) => `f2s-chat:${pairId}`;

function readStoredMessages(pairId: string | null): MessageDTO[] {
  if (!pairId) return [];
  try {
    const raw = localStorage.getItem(chatKey(pairId));
    if (!raw) return [];
    const parsed = JSON.parse(raw) as unknown;
    return Array.isArray(parsed) ? (parsed as MessageDTO[]).filter((m) => m && typeof m.id === 'string' && !isLocal(m.id)) : [];
  } catch {
    return [];
  }
}

function writeStoredMessages(pairId: string | null, list: MessageDTO[]) {
  if (!pairId) return;
  try {
    const persisted = list.filter((m) => !isLocal(m.id)).slice(-MAX_LOCAL_CHATS);
    localStorage.setItem(chatKey(pairId), JSON.stringify(persisted));
  } catch {
    /* storage quota or private mode */
  }
}

function toggleReactionMap(prev: Record<string, string[]> | undefined, userId: string, emoji: string): Record<string, string[]> {
  const next: Record<string, string[]> = { ...(prev ?? {}) };
  const users = next[emoji] ?? [];
  if (users.includes(userId)) {
    const filtered = users.filter((u) => u !== userId);
    if (filtered.length) next[emoji] = filtered;
    else delete next[emoji];
  } else {
    next[emoji] = [...users, userId];
  }
  return next;
}

/** Replace by id, or by clientId (that's how an optimistic message becomes the real one), else append. */
function merge(list: MessageDTO[], m: MessageDTO): MessageDTO[] {
  const i = list.findIndex((x) => x.id === m.id || (!!m.clientId && x.clientId === m.clientId));
  if (i === -1) return [...list, m];
  const next = list.slice();
  next[i] = m;
  return next;
}

export function useChat(socket: ApiSocket | null, pair: PairDTO | null, meId: string | undefined, onError: (m: string) => void): ChatApi {
  const pairId = pair?.id ?? null;
  const [messages, setMessages] = useState<MessageDTO[]>(() => readStoredMessages(pairId));
  const [hasMore, setHasMore] = useState(false);
  const [loading, setLoading] = useState(false);
  const [unread, setUnread] = useState(0);
  const [partnerTyping, setPartnerTyping] = useState(false);
  const [pending, setPending] = useState<ReadonlySet<string>>(new Set());
  const [failed, setFailed] = useState<ReadonlySet<string>>(new Set());

  const outbox = useRef(new Map<string, ChatSendPayload>());
  const latest = useRef(messages);
  latest.current = messages;
  const typingState = useRef({ on: false, at: 0 });
  const typingTimer = useRef<number | undefined>(undefined);

  useEffect(() => {
    writeStoredMessages(pairId, messages);
  }, [pairId, messages]);

  const reset = useCallback(() => {
    setMessages(readStoredMessages(pairId));
    setHasMore(false);
    setUnread(0);
    setPartnerTyping(false);
    setPending(new Set());
    setFailed(new Set());
    outbox.current.clear();
  }, [pairId]);

  /* initial history, and again after every reconnect so nothing sent while offline is missed */
  const load = useCallback(async () => {
    if (!pairId) return;
    setLoading(true);
    try {
      const page = await endpoints.history();
      setMessages((cur) => page.items.reduce(merge, cur));
      setHasMore(page.hasMore);
      if (page.unread > 0) setUnread(page.unread);
    } catch {
      /* browser-stored messages remain available even offline */
    } finally {
      setLoading(false);
    }
  }, [pairId]);

  useEffect(() => {
    reset();
    void load();
  }, [pairId, reset, load]);

  useEffect(() => {
    if (!socket || !pairId || !meId) return;
    const onMsg = (m: MessageDTO) => {
      setMessages((l) => merge(l, m));
      if (m.senderId !== meId && m.kind !== 'system') setUnread((n) => n + 1);
      if (m.senderId !== meId) setPartnerTyping(false);
    };
    const onUpdate = (m: MessageDTO) => setMessages((l) => l.map((x) => (x.id === m.id ? m : x)));
    const onPatch = (p: { id: string; senderId: string; text: string; editedAt: string }) => {
      setMessages((l) => l.map((x) => (x.id === p.id && x.senderId === p.senderId ? { ...x, text: p.text, editedAt: p.editedAt } : x)));
    };
    const onDelete = (p: { id: string; senderId: string }) => {
      setMessages((l) => l.filter((x) => !(x.id === p.id && x.senderId === p.senderId)));
    };
    const onReact = (p: { id: string; userId: string; emoji: string }) => {
      if (p.userId === meId) return;
      setMessages((l) => l.map((x) => (x.id === p.id ? { ...x, reactions: toggleReactionMap(x.reactions, p.userId, p.emoji) } : x)));
    };
    const onTyping = (p: { userId: string; typing: boolean }) => {
      if (p.userId === meId) return;
      setPartnerTyping(p.typing);
      window.clearTimeout(typingTimer.current);
      if (p.typing) typingTimer.current = window.setTimeout(() => setPartnerTyping(false), 5000);
    };
    const onRead = (p: { userId: string; upTo: string; at: string }) => {
      if (p.userId === meId) return;
      setMessages((l) => l.map((m) => (m.senderId === meId && !m.readAt && !isLocal(m.id) && m.id <= p.upTo ? { ...m, readAt: p.at } : m)));
    };
    socket.on('chat:message', onMsg);
    socket.on('chat:message:update', onUpdate);
    socket.on('chat:message:patch', onPatch);
    socket.on('chat:message:delete', onDelete);
    socket.on('chat:message:react', onReact);
    socket.on('chat:typing', onTyping);
    socket.on('chat:read', onRead);
    socket.io.on('reconnect', load);
    return () => {
      socket.off('chat:message', onMsg);
      socket.off('chat:message:update', onUpdate);
      socket.off('chat:message:patch', onPatch);
      socket.off('chat:message:delete', onDelete);
      socket.off('chat:message:react', onReact);
      socket.off('chat:typing', onTyping);
      socket.off('chat:read', onRead);
      socket.io.off('reconnect', load);
      window.clearTimeout(typingTimer.current);
    };
  }, [socket, pairId, meId, load]);

  const settle = useCallback((clientId: string, ok: boolean, dto?: MessageDTO) => {
    setPending((s) => {
      const n = new Set(s);
      n.delete(clientId);
      return n;
    });
    if (ok) {
      outbox.current.delete(clientId);
      if (dto) setMessages((l) => merge(l, dto));
    } else {
      setFailed((s) => new Set(s).add(clientId));
    }
  }, []);

  const dispatch = useCallback(
    (payload: ChatSendPayload & { clientId: string }) => {
      outbox.current.set(payload.clientId, payload);
      setPending((s) => new Set(s).add(payload.clientId));
      setFailed((s) => {
        const n = new Set(s);
        n.delete(payload.clientId);
        return n;
      });
      const send = socket?.connected
        ? ask<MessageDTO>(socket, 'chat:send', payload)
        : endpoints.sendMessage(payload).then((r) => r.message);
      send
        .then((dto) => settle(payload.clientId, true, dto))
        .catch((err: Error) => {
          settle(payload.clientId, false);
          onError(err.message);
        });
    },
    [socket, settle, onError],
  );

  const addLocal = useCallback(
    (clientId: string, partial: Partial<MessageDTO>) => {
      if (!pairId || !meId) return;
      const local: MessageDTO = {
        id: `local-${clientId}`,
        pairId,
        senderId: meId,
        kind: 'text',
        text: '',
        clientId,
        createdAt: new Date().toISOString(),
        readAt: null,
        ...partial,
      };
      setMessages((l) => merge(l, local));
    },
    [pairId, meId],
  );

  const sendText = useCallback(
    (raw: string, replyTo?: ReplyRef | null) => {
      const text = raw.trim();
      if (!text) return;
      const clientId = uid();
      addLocal(clientId, { kind: 'text', text, ...(replyTo ? { replyTo } : {}) });
      dispatch({ kind: 'text', text, clientId, ...(replyTo ? { replyTo } : {}) });
    },
    [addLocal, dispatch],
  );

  const sendSticker = useCallback(
    (id: string, replyTo?: ReplyRef | null) => {
      const text = id.trim();
      if (!text) return;
      const clientId = uid();
      addLocal(clientId, { kind: 'sticker', text, ...(replyTo ? { replyTo } : {}) });
      dispatch({ kind: 'sticker', text, clientId, ...(replyTo ? { replyTo } : {}) });
    },
    [addLocal, dispatch],
  );

  const sendGif = useCallback(
    (rawUrl: string, replyTo?: ReplyRef | null) => {
      const text = rawUrl.trim();
      if (!text) return;
      const clientId = uid();
      addLocal(clientId, { kind: 'gif', text, ...(replyTo ? { replyTo } : {}) });
      dispatch({ kind: 'gif', text, clientId, ...(replyTo ? { replyTo } : {}) });
    },
    [addLocal, dispatch],
  );

  const sendImage = useCallback(
    async (file: File, replyTo?: ReplyRef | null) => {
      const clientId = uid();
      const preview = URL.createObjectURL(file);
      addLocal(clientId, { kind: 'image', media: { kind: 'image', publicId: '', url: preview }, ...(replyTo ? { replyTo } : {}) });
      setPending((s) => new Set(s).add(clientId));
      try {
        const up = await uploadToCloudinary('chat_image', await prepareImage(file));
        dispatch({ kind: 'image', media: { publicId: up.publicId, width: up.width, height: up.height }, clientId, ...(replyTo ? { replyTo } : {}) });
      } catch (err) {
        settle(clientId, false);
        onError((err as Error).message);
      }
    },
    [addLocal, dispatch, settle, onError],
  );

  const sendVoice = useCallback(
    async (blob: Blob, seconds: number, replyTo?: ReplyRef | null) => {
      const clientId = uid();
      addLocal(clientId, { kind: 'voice', media: { kind: 'voice', publicId: '', url: URL.createObjectURL(blob), duration: seconds }, ...(replyTo ? { replyTo } : {}) });
      setPending((s) => new Set(s).add(clientId));
      try {
        const up = await uploadToCloudinary('chat_voice', blob);
        dispatch({ kind: 'voice', media: { publicId: up.publicId, duration: Math.max(0.3, up.duration ?? seconds) }, clientId, ...(replyTo ? { replyTo } : {}) });
      } catch (err) {
        settle(clientId, false);
        onError((err as Error).message);
      }
    },
    [addLocal, dispatch, settle, onError],
  );

  const editMessage = useCallback(
    (id: string, raw: string) => {
      const text = raw.trim();
      if (!text || !meId) return;
      const editedAt = new Date().toISOString();
      setMessages((l) => l.map((m) => (m.id === id && m.senderId === meId ? { ...m, text, editedAt } : m)));
      socket?.emit('chat:edit', { id, text });
    },
    [meId, socket],
  );

  const deleteMessage = useCallback(
    (id: string) => {
      if (!meId) return;
      setMessages((l) => l.filter((m) => !(m.id === id && m.senderId === meId)));
      socket?.emit('chat:delete', { id });
    },
    [meId, socket],
  );

  const reactMessage = useCallback(
    (id: string, emoji: string) => {
      if (!meId) return;
      setMessages((l) => l.map((m) => (m.id === id ? { ...m, reactions: toggleReactionMap(m.reactions, meId, emoji) } : m)));
      socket?.emit('chat:react', { id, emoji });
    },
    [meId, socket],
  );

  const retry = useCallback(
    (clientId: string) => {
      const payload = outbox.current.get(clientId);
      if (payload) dispatch({ ...payload, clientId });
      else {
        // An upload that never finished has no payload to resend: drop it so the person can pick the file again.
        setMessages((l) => l.filter((m) => m.clientId !== clientId));
        setFailed((s) => {
          const n = new Set(s);
          n.delete(clientId);
          return n;
        });
      }
    },
    [dispatch],
  );

  const loadOlder = useCallback(async () => {
    const first = latest.current.find((m) => !isLocal(m.id));
    if (!first || loading) return;
    setLoading(true);
    try {
      const page = await endpoints.history(first.id);
      setMessages((l) => [...page.items, ...l]);
      setHasMore(page.hasMore);
    } finally {
      setLoading(false);
    }
  }, [loading]);

  const setTyping = useCallback(
    (on: boolean) => {
      if (!socket) return;
      const s = typingState.current;
      const now = Date.now();
      if (on === s.on && (!on || now - s.at < 3000)) return;
      s.on = on;
      s.at = now;
      socket.emit('chat:typing', { typing: on });
    },
    [socket],
  );

  const markRead = useCallback(() => {
    const lastIncoming = [...latest.current].reverse().find((m) => m.senderId && m.senderId !== meId && !isLocal(m.id));
    if (!lastIncoming) return;
    setUnread(0);
    if (!lastIncoming.readAt) {
      if (socket?.connected) {
        socket.emit('chat:read', { upTo: lastIncoming.id });
      } else {
        void endpoints.markChatRead().catch(() => undefined);
      }
      setMessages((l) => l.map((m) => (m.senderId !== meId && !m.readAt && m.id <= lastIncoming.id ? { ...m, readAt: new Date().toISOString() } : m)));
    }
  }, [socket, meId]);

  useEffect(() => {
    if (!pairId || socket?.connected) return;
    const t = window.setInterval(() => {
      if (document.visibilityState === 'visible') void load();
    }, 1500);
    return () => window.clearInterval(t);
  }, [pairId, socket, load]);

  return { messages, hasMore, loading, unread, partnerTyping, pending, failed, sendText, sendSticker, sendGif, sendImage, sendVoice, editMessage, deleteMessage, reactMessage, retry, loadOlder, setTyping, markRead, reset };
}
