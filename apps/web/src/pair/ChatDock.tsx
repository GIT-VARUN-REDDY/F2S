import { RevealImage } from '../ui/RevealImage';
import { useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState, type PointerEvent as ReactPointerEvent, type ReactNode } from 'react';
import { GAME_META, ICEBREAKERS, MESSAGE_MAX, MOOD_BY_ID, type MessageDTO, type ReplyRef } from '@f2s/shared';
import { clock, cx, dayLabel, timeOfDay } from '../lib/format';
import { useMedia } from '../lib/media';
import { navigate } from '../lib/router';
import { ask } from '../lib/socket';
import { useAuth } from '../state/auth';
import { useCallState, useChatState, useLive } from '../state/live';
import { useToast } from '../state/toast';
import { Avatar, Badge, Button, Chip, IconButton, Menu, MenuItem, Modal } from '../ui/kit';
import { Icon } from '../ui/icons';

/* ------------------------------------------------------------------ */
/* Voice recording                                                     */
/* ------------------------------------------------------------------ */

const MAX_VOICE_SECONDS = 120;

function pickMime(): string | undefined {
  if (typeof MediaRecorder === 'undefined') return undefined;
  return ['audio/webm;codecs=opus', 'audio/webm', 'audio/mp4', 'audio/ogg;codecs=opus'].find((t) => MediaRecorder.isTypeSupported(t));
}

interface Recording {
  recorder: MediaRecorder;
  stream: MediaStream;
  chunks: Blob[];
  startedAt: number;
  timer: number;
}

function useVoiceRecorder(onError: (message: string) => void) {
  const [state, setState] = useState({ active: false, seconds: 0 });
  const rec = useRef<Recording | null>(null);
  const supported = typeof MediaRecorder !== 'undefined' && !!navigator.mediaDevices?.getUserMedia;

  const release = useCallback(() => {
    const r = rec.current;
    if (!r) return;
    window.clearInterval(r.timer);
    r.stream.getTracks().forEach((t) => t.stop());
    rec.current = null;
    setState({ active: false, seconds: 0 });
  }, []);

  const start = useCallback(async () => {
    if (rec.current) return;
    try {
      const stream = await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true } });
      const mime = pickMime();
      const recorder = new MediaRecorder(stream, mime ? { mimeType: mime } : undefined);
      const chunks: Blob[] = [];
      recorder.ondataavailable = (e) => {
        if (e.data.size) chunks.push(e.data);
      };
      const startedAt = Date.now();
      const timer = window.setInterval(() => setState({ active: true, seconds: Math.floor((Date.now() - startedAt) / 1000) }), 250);
      recorder.start();
      rec.current = { recorder, stream, chunks, startedAt, timer };
      setState({ active: true, seconds: 0 });
    } catch (err) {
      const name = (err as DOMException)?.name;
      onError(name === 'NotAllowedError' ? 'Allow microphone access in your browser to send voice notes.' : "We couldn't start the microphone.");
    }
  }, [onError]);

  const stop = useCallback(
    () =>
      new Promise<{ blob: Blob; seconds: number } | null>((resolve) => {
        const r = rec.current;
        if (!r) return resolve(null);
        r.recorder.onstop = () => {
          const seconds = (Date.now() - r.startedAt) / 1000;
          const blob = new Blob(r.chunks, { type: r.recorder.mimeType || 'audio/webm' });
          release();
          resolve(seconds < 0.5 ? null : { blob, seconds });
        };
        r.recorder.stop();
      }),
    [release],
  );

  const cancel = useCallback(() => {
    const r = rec.current;
    if (!r) return;
    r.recorder.onstop = null;
    try {
      r.recorder.stop();
    } catch {
      /* already stopped */
    }
    release();
  }, [release]);

  useEffect(() => cancel, [cancel]);
  return { supported, ...state, start, stop, cancel };
}

/* ------------------------------------------------------------------ */
/* Message parts                                                       */
/* ------------------------------------------------------------------ */

function VoiceNote({ url, duration }: { url: string; duration: number }) {
  const audio = useRef<HTMLAudioElement>(null);
  const [playing, setPlaying] = useState(false);
  const [time, setTime] = useState(0);
  const total = Math.max(0.1, duration);

  const toggle = () => {
    const el = audio.current;
    if (!el) return;
    if (el.paused) void el.play().catch(() => undefined);
    else el.pause();
  };

  return (
    <div className="voice">
      <button type="button" className="voice__btn" onClick={toggle} aria-label={playing ? 'Pause voice note' : 'Play voice note'}>
        <Icon name={playing ? 'pause' : 'play'} />
      </button>
      <div className="voice__track" role="progressbar" aria-valuemin={0} aria-valuemax={Math.round(total)} aria-valuenow={Math.round(time)} aria-label="Voice note progress">
        <span style={{ width: `${Math.min(100, (time / total) * 100)}%` }} />
      </div>
      <span className="voice__time">{clock(Math.round(playing || time > 0 ? time : total))}</span>
      <audio
        ref={audio}
        src={url}
        preload="none"
        onPlay={() => setPlaying(true)}
        onPause={() => setPlaying(false)}
        onEnded={() => {
          setPlaying(false);
          setTime(0);
        }}
        onTimeUpdate={(e) => setTime(e.currentTarget.currentTime)}
      />
    </div>
  );
}

function GameInviteCard({ message, mine }: { message: MessageDTO; mine: boolean }) {
  const { socket } = useLive();
  const toast = useToast();
  const [busy, setBusy] = useState(false);
  const game = message.game!;
  if (!Object.prototype.hasOwnProperty.call(GAME_META, game.type)) {
    return <p>Game invite no longer available</p>;
  }
  const meta = GAME_META[game.type];

  const respond = async (accept: boolean) => {
    if (!socket) return;
    setBusy(true);
    try {
      await ask(socket, 'game:respond', { accept });
      if (accept) navigate('/pair?tab=games');
    } catch (err) {
      toast.error((err as Error).message);
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="ginvite">
      <span className="ginvite__emoji" aria-hidden="true">
        {meta.emoji}
      </span>
      <div className="grow">
        <p className="ginvite__title">{meta.label}</p>
        <p className="ginvite__sub">
          {game.status === 'pending' ? (mine ? 'Waiting for a reply…' : 'Wants to play with you') : game.status === 'accepted' ? 'Accepted' : 'Declined or expired'}
        </p>
        {game.status === 'pending' ? (
          <div className="ginvite__actions">
            {mine ? (
              <Button size="sm" variant="ghost" loading={busy} onClick={() => void respond(false)}>
                Cancel
              </Button>
            ) : (
              <>
                <Button size="sm" variant="primary" loading={busy} onClick={() => void respond(true)}>
                  Play
                </Button>
                <Button size="sm" variant="ghost" disabled={busy} onClick={() => void respond(false)}>
                  Not now
                </Button>
              </>
            )}
          </div>
        ) : null}
      </div>
    </div>
  );
}

function replyPreviewText(m: { kind: MessageDTO['kind']; text: string }): string {
  if (m.kind === 'image') return 'Photo';
  if (m.kind === 'voice') return 'Voice note';
  if (m.kind === 'sticker') return 'Sticker';
  if (m.kind === 'gif') return 'GIF';
  if (m.kind === 'game_invite') return 'Game invite';
  return m.text.slice(0, 120);
}

function Bubble({
  message,
  mine,
  me,
  partnerFirst,
  onOpenImage,
}: {
  message: MessageDTO;
  mine: boolean;
  me: string;
  partnerFirst: string;
  onOpenImage: (url: string) => void;
}) {
  const quote = message.replyTo ? (
    <div className="msg__reply-quote">
      <strong>{message.replyTo.senderId === me ? 'You' : partnerFirst}</strong>
      <span className="truncate">{replyPreviewText(message.replyTo)}</span>
    </div>
  ) : null;

  if (message.kind === 'image' && message.media) {
    const { url, width, height } = message.media;
    return (
      <div className="bubble bubble--wrap">
        {quote}
        <button type="button" className="bubble--media" onClick={() => onOpenImage(url)} aria-label="Open photo">
          <RevealImage src={url} width={width || undefined} height={height || undefined} alt="Shared photo" loading="lazy" decoding="async" />
        </button>
      </div>
    );
  }
  if (message.kind === 'voice' && message.media) {
    return (
      <div className="bubble bubble--voice">
        {quote}
        <VoiceNote url={message.media.url} duration={message.media.duration ?? 0} />
      </div>
    );
  }
  if (message.kind === 'sticker') {
    const st = CHAT_STICKERS.find((s) => s.id === message.text) ?? { id: message.text, emoji: '✨', label: 'Sticker', anim: 'pulse' as const };
    return (
      <div className="bubble bubble--sticker">
        {quote}
        <div className={cx('sticker', `sticker--${st.anim}`)}>
          <span className="sticker__emoji" aria-hidden="true">
            {st.emoji}
          </span>
          <span className="sticker__label">{st.label}</span>
        </div>
      </div>
    );
  }
  if (message.kind === 'gif') {
    return (
      <div className="bubble bubble--wrap">
        {quote}
        <button type="button" className="bubble--media" onClick={() => onOpenImage(message.text)} aria-label="Open GIF">
          <RevealImage src={message.text} alt="GIF" loading="lazy" decoding="async" />
        </button>
      </div>
    );
  }
  if (message.kind === 'game_invite' && message.game) {
    return (
      <div className="bubble bubble--invite">
        {quote}
        <GameInviteCard message={message} mine={mine} />
      </div>
    );
  }
  return (
    <div className="bubble">
      {quote}
      <span>{message.text}</span>
    </div>
  );
}

const QUICK_REACTIONS = ['❤️', '😂', '😮', '😢', '🙏', '👍'];
const CHAT_EMOJIS = [
  '😀', '😂', '🥹', '😍', '🥰', '😘', '😜', '🤩',
  '🥳', '😎', '🤔', '😴', '😭', '😮', '🤗', '🙈',
  '❤️', '🩷', '🧡', '💜', '🩵', '💔', '✨', '🔥',
  '🎉', '💯', '👏', '🙌', '👍', '👎', '🫶', '🙏',
  '☕', '🍕', '🍿', '🍫', '🌸', '🌙', '⭐', '🎵',
];

const CHAT_STICKERS = [
  { id: 'love', emoji: '💖', label: 'Love u', anim: 'pulse' },
  { id: 'hug', emoji: '🫂', label: 'Big hug', anim: 'bounce' },
  { id: 'haha', emoji: '🤣', label: 'Haha!', anim: 'wiggle' },
  { id: 'yay', emoji: '🥳', label: 'Yay!!', anim: 'bounce' },
  { id: 'fire', emoji: '🔥', label: 'On fire', anim: 'pulse' },
  { id: 'kiss', emoji: '😘', label: 'Mwah', anim: 'float' },
  { id: 'wow', emoji: '🤩', label: 'Amazing', anim: 'bounce' },
  { id: 'clap', emoji: '👏', label: 'Bravo!', anim: 'wiggle' },
  { id: 'sleepy', emoji: '🌙', label: 'Goodnight', anim: 'float' },
  { id: 'coffee', emoji: '☕', label: 'Coffee?', anim: 'float' },
  { id: 'sorry', emoji: '🥹', label: 'Sorry', anim: 'pulse' },
  { id: 'hi', emoji: '👋', label: 'Hey!', anim: 'wiggle' },
] as const;

function MessageRow({
  message,
  mine,
  me,
  partnerFirst,
  isPending,
  isFailed,
  endsGroup,
  status,
  onOpenImage,
  onReply,
  onEdit,
  onDelete,
  onReact,
  onRetry,
}: {
  message: MessageDTO;
  mine: boolean;
  me: string;
  partnerFirst: string;
  isPending: boolean;
  isFailed: boolean;
  endsGroup: boolean;
  status: string | null;
  onOpenImage: (url: string) => void;
  onReply: (m: MessageDTO) => void;
  onEdit: (m: MessageDTO) => void;
  onDelete: (id: string) => void;
  onReact: (id: string, emoji: string) => void;
  onRetry: (cid: string) => void;
}) {
  const dragRef = useRef<{ id: number; startX: number; startY: number; active: boolean } | null>(null);
  const [dx, setDx] = useState(0);
  const canMutate = mine && !message.id.startsWith('local-') && message.kind !== 'game_invite';

  const onDown = (e: ReactPointerEvent<HTMLDivElement>) => {
    if ((e.target as HTMLElement).closest('button, a, audio, .menu')) return;
    dragRef.current = { id: e.pointerId, startX: e.clientX, startY: e.clientY, active: false };
  };

  const onMove = (e: ReactPointerEvent<HTMLDivElement>) => {
    const d = dragRef.current;
    if (!d || d.id !== e.pointerId) return;
    const rawX = e.clientX - d.startX;
    const rawY = e.clientY - d.startY;
    if (!d.active) {
      if (rawX < 8) return;
      if (Math.abs(rawY) > Math.abs(rawX) * 1.1) {
        dragRef.current = null;
        return;
      }
      d.active = true;
      e.currentTarget.setPointerCapture(e.pointerId);
    }
    setDx(Math.min(64, Math.max(0, rawX)));
  };

  const onEnd = (e: ReactPointerEvent<HTMLDivElement>) => {
    const d = dragRef.current;
    if (!d || d.id !== e.pointerId) return;
    dragRef.current = null;
    if (d.active && e.type === 'pointerup' && dx >= 42) {
      onReply(message);
    }
    setDx(0);
  };

  const cid = message.clientId ?? '';

  return (
    <li className={cx('msg', mine ? 'msg--mine' : 'msg--theirs', isFailed && 'is-failed', isPending && 'is-pending')}>
      <div
        className={cx('msg__row', dx > 0 && 'is-swiping')}
        style={dx > 0 ? { transform: `translate3d(${dx}px, 0, 0)` } : undefined}
        onPointerDown={onDown}
        onPointerMove={onMove}
        onPointerUp={onEnd}
        onPointerCancel={onEnd}
      >
        {dx > 10 ? (
          <span className="msg__swipe-hint" style={{ opacity: Math.min(1, dx / 42) }} aria-hidden="true">
            <Icon name="reply" size={16} />
          </span>
        ) : null}
        <Bubble message={message} mine={mine} me={me} partnerFirst={partnerFirst} onOpenImage={onOpenImage} />
        <div className="msg__actions">
          <IconButton icon="reply" label="Reply" className="msg__act" onClick={() => onReply(message)} />
          <Menu
            label="Message options"
            align={mine ? 'right' : 'left'}
            trigger={({ toggle, props }) => <IconButton icon="more" label="Message options" className="msg__act" onClick={toggle} {...props} />}
          >
            {!message.id.startsWith('local-') ? (
              <div className="msg__react-bar" role="group" aria-label="React to message">
                {QUICK_REACTIONS.map((emoji) => (
                  <button
                    key={emoji}
                    type="button"
                    className={cx('msg__react-opt', message.reactions?.[emoji]?.includes(me) && 'is-on')}
                    onClick={() => onReact(message.id, emoji)}
                    aria-label={`React with ${emoji}`}
                  >
                    {emoji}
                  </button>
                ))}
              </div>
            ) : null}
            <MenuItem icon="reply" onClick={() => onReply(message)}>
              Reply
            </MenuItem>
            {canMutate && message.kind === 'text' ? (
              <MenuItem icon="pencil" onClick={() => onEdit(message)}>
                Edit
              </MenuItem>
            ) : null}
            {canMutate ? (
              <MenuItem icon="trash" danger onClick={() => onDelete(message.id)}>
                Delete
              </MenuItem>
            ) : null}
          </Menu>
        </div>
      </div>
      {message.reactions && Object.keys(message.reactions).length > 0 ? (
        <div className="msg__reacts" role="group" aria-label="Message reactions">
          {Object.entries(message.reactions).map(([emoji, users]) => (
            <button
              key={emoji}
              type="button"
              className={cx('msg__react-pill', users.includes(me) && 'is-on')}
              onClick={() => onReact(message.id, emoji)}
            >
              <span>{emoji}</span>
              {users.length > 1 ? <span>{users.length}</span> : null}
            </button>
          ))}
        </div>
      ) : null}
      {isFailed ? (
        <span className="msg__meta msg__meta--error">
          Not sent.{' '}
          <button type="button" onClick={() => onRetry(cid)}>
            Try again
          </button>
        </span>
      ) : endsGroup || status || message.editedAt ? (
        <span className="msg__meta">
          {message.editedAt ? 'edited' : ''}
          {message.editedAt && (endsGroup || status) ? ' · ' : ''}
          {endsGroup ? timeOfDay(message.createdAt) : ''}
          {endsGroup && status ? ' · ' : ''}
          {status}
        </span>
      ) : null}
    </li>
  );
}

/* ------------------------------------------------------------------ */
/* Panel                                                               */
/* ------------------------------------------------------------------ */

function ChatPanel({ open }: { open: boolean }) {
  const { pair, connected, setChatOpen } = useLive();
  const { user } = useAuth();
  const chat = useChatState();
  const call = useCallState();
  const toast = useToast();
  const coarse = useMedia('(pointer: coarse)');

  const [text, setText] = useState('');
  const [ice, setIce] = useState(false);
  const [emojiOpen, setEmojiOpen] = useState(false);
  const [trayTab, setTrayTab] = useState<'emojis' | 'stickers' | 'gifs'>('emojis');
  const [gifUrl, setGifUrl] = useState('');
  const [photo, setPhoto] = useState<string | null>(null);
  const [replyTo, setReplyTo] = useState<ReplyRef | null>(null);
  const [editing, setEditing] = useState<MessageDTO | null>(null);
  const field = useRef<HTMLTextAreaElement>(null);
  const files = useRef<HTMLInputElement>(null);
  const gifFiles = useRef<HTMLInputElement>(null);
  const scroller = useRef<HTMLDivElement>(null);
  const stick = useRef(true);
  const prepend = useRef<{ h: number; top: number } | null>(null);
  const idle = useRef<number | undefined>(undefined);
  const voice = useVoiceRecorder(toast.error);

  const me = user!.id;
  const partner = pair!.partner;
  const { messages, partnerTyping } = chat;
  const starters = useMemo(() => [...ICEBREAKERS].sort(() => Math.random() - 0.5).slice(0, 3), [pair!.id]);

  // Focus the input whenever the panel becomes visible
  useEffect(() => {
    if (open) field.current?.focus({ preventScroll: true });
  }, [open]);

  const resize = () => {
    const el = field.current;
    if (!el) return;
    el.style.height = 'auto';
    el.style.height = `${Math.min(el.scrollHeight, 120)}px`;
  };

  const submit = () => {
    if (!text.trim()) return;
    if (editing) {
      chat.editMessage(editing.id, text);
      setEditing(null);
    } else {
      chat.sendText(text, replyTo);
      setReplyTo(null);
    }
    setText('');
    chat.setTyping(false);
    window.clearTimeout(idle.current);
    requestAnimationFrame(resize);
  };

  const onChange = (value: string) => {
    setText(value);
    chat.setTyping(value.length > 0);
    window.clearTimeout(idle.current);
    idle.current = window.setTimeout(() => chat.setTyping(false), 2500);
    resize();
  };

  useEffect(() => () => window.clearTimeout(idle.current), []);

  /* keep the newest message in view, but never yank someone who scrolled up to read history */
  const onScroll = () => {
    const el = scroller.current;
    if (el) stick.current = el.scrollHeight - el.scrollTop - el.clientHeight < 140;
  };
  useLayoutEffect(() => {
    const el = scroller.current;
    if (!el) return;
    if (prepend.current) {
      el.scrollTop = el.scrollHeight - prepend.current.h + prepend.current.top;
      prepend.current = null;
      return;
    }
    if (stick.current || messages[messages.length - 1]?.senderId === me) el.scrollTop = el.scrollHeight;
  }, [messages, partnerTyping, me]);

  const loadOlder = async () => {
    const el = scroller.current;
    if (el) prepend.current = { h: el.scrollHeight, top: el.scrollTop };
    await chat.loadOlder().catch(() => {
      prepend.current = null;
    });
  };

  const sendVoice = useCallback(async () => {
    const r = await voice.stop();
    if (r) {
      const ref = replyTo;
      setReplyTo(null);
      await chat.sendVoice(r.blob, r.seconds, ref);
    }
  }, [voice, chat, replyTo]);

  useEffect(() => {
    if (voice.seconds >= MAX_VOICE_SECONDS) void sendVoice();
  }, [voice.seconds, sendVoice]);

  const onFile = async (file: File | undefined) => {
    if (!file) return;
    if (!file.type.startsWith('image/')) {
      toast.error('Choose an image file.');
      return;
    }
    const ref = replyTo;
    setReplyTo(null);
    await chat.sendImage(file, ref);
  };

  const startReply = (m: MessageDTO) => {
    setEditing(null);
    setReplyTo({ id: m.id, senderId: m.senderId, kind: m.kind, text: replyPreviewText(m) });
    field.current?.focus();
  };

  const startEdit = (m: MessageDTO) => {
    setReplyTo(null);
    setEditing(m);
    setText(m.text);
    requestAnimationFrame(() => {
      resize();
      field.current?.focus();
    });
  };

  const insertEmoji = (emoji: string) => {
    const el = field.current;
    const start = el?.selectionStart ?? text.length;
    const end = el?.selectionEnd ?? text.length;
    const next = text.slice(0, start) + emoji + text.slice(end);
    onChange(next.slice(0, MESSAGE_MAX));
    requestAnimationFrame(() => {
      if (!el) return;
      el.focus();
      const pos = Math.min(start + emoji.length, MESSAGE_MAX);
      el.setSelectionRange(pos, pos);
    });
  };

  const partnerFirst = partner.name.split(' ')[0];
  const lastMineId = useMemo(() => [...messages].reverse().find((m) => m.senderId === me && !m.id.startsWith('local-'))?.id, [messages, me]);

  const items: ReactNode[] = [];
  messages.forEach((m, i) => {
    const prev = messages[i - 1];
    const next = messages[i + 1];
    if (!prev || dayLabel(prev.createdAt) !== dayLabel(m.createdAt)) {
      items.push(
        <li key={`d-${m.id}`} className="chat__day" aria-hidden="true">
          <span>{dayLabel(m.createdAt)}</span>
        </li>,
      );
    }
    if (m.kind === 'system') {
      items.push(
        <li key={m.id} className="chat__system">
          {m.text}
        </li>,
      );
      return;
    }
    const mine = m.senderId === me;
    const cid = m.clientId ?? '';
    const isPending = chat.pending.has(cid);
    const isFailed = chat.failed.has(cid);
    const endsGroup = !next || next.senderId !== m.senderId || next.kind === 'system' || new Date(next.createdAt).getTime() - new Date(m.createdAt).getTime() > 180_000;
    const status = isFailed ? null : isPending || m.id.startsWith('local-') ? 'Sending…' : m.id === lastMineId ? (m.readAt ? `Seen ${timeOfDay(m.readAt)}` : 'Delivered') : null;
    items.push(
      <MessageRow
        key={m.id}
        message={m}
        mine={mine}
        me={me}
        partnerFirst={partnerFirst}
        isPending={isPending}
        isFailed={isFailed}
        endsGroup={endsGroup}
        status={status}
        onOpenImage={setPhoto}
        onReply={startReply}
        onEdit={startEdit}
        onDelete={chat.deleteMessage}
        onReact={chat.reactMessage}
        onRetry={chat.retry}
      />,
    );
  });

  const callBusy = call.phase !== 'idle';
  const mood = (partner.mood ? MOOD_BY_ID[partner.mood] : undefined);
  const status = partnerTyping
    ? 'Typing…'
    : `${partner.online ? 'Online' : 'Offline'}${mood ? ` · ${mood.emoji} ${mood.label}` : ''}`;

  return (
    <section className={cx('chat glass glass--solid glass--xl', !open && 'chat--hidden')} role="dialog" aria-label={`Chat with ${partner.name}`} aria-hidden={!open} onKeyDown={(e) => e.key === 'Escape' && setChatOpen(false)}>
      <header className="chat__head">
        <Avatar name={partner.name} photo={partner.photo} size={40} online={partner.online} />
        <div className="grow">
          <p className="chat__name truncate">{partner.name}</p>
          <p className={cx('chat__status truncate', partnerTyping && 'is-typing')} aria-live="polite">
            {status}
          </p>
        </div>
        <IconButton icon="phone" label="Start voice call" disabled={callBusy || !connected} onClick={() => void call.start('audio')} />
        <IconButton icon="video" label="Start video call" disabled={callBusy || !connected} onClick={() => void call.start('video')} />
        <IconButton icon="chevronDown" label="Close chat" onClick={() => setChatOpen(false)} />
      </header>

      <div className="chat__scroll" ref={scroller} onScroll={onScroll}>
        {chat.hasMore ? (
          <div className="chat__more">
            <Button size="sm" variant="ghost" loading={chat.loading} onClick={() => void loadOlder()}>
              Load earlier messages
            </Button>
          </div>
        ) : null}

        {messages.length === 0 && !chat.loading ? (
          <div className="chat__empty">
            <Avatar name={partner.name} photo={partner.photo} size={64} />
            <h3>You're paired with {partner.name}</h3>
            <p>Say hi, or break the ice with one tap.</p>
            <div className="chip-row">
              {starters.map((s) => (
                <Chip key={s} onClick={() => chat.sendText(s)}>
                  {s}
                </Chip>
              ))}
            </div>
          </div>
        ) : (
          <ul className="chat__list" aria-label="Messages">
            {items}
            {partnerTyping ? (
              <li className="msg msg--theirs" aria-hidden="true">
                <div className="bubble bubble--typing">
                  <i />
                  <i />
                  <i />
                </div>
              </li>
            ) : null}
          </ul>
        )}
      </div>

      {ice ? (
        <div className="chat__ice" role="group" aria-label="Icebreakers">
          {ICEBREAKERS.map((s) => (
            <Chip
              key={s}
              onClick={() => {
                chat.sendText(s, replyTo);
                setReplyTo(null);
                setIce(false);
              }}
            >
              {s}
            </Chip>
          ))}
        </div>
      ) : null}

      {emojiOpen ? (
        <div className="chat__tray" role="group" aria-label="Emojis, Stickers and GIFs">
          <div className="chat__tray-tabs" role="tablist">
            {(['emojis', 'stickers', 'gifs'] as const).map((t) => (
              <button key={t} type="button" role="tab" aria-selected={trayTab === t} className={cx('chat__tray-tab', trayTab === t && 'is-on')} onClick={() => setTrayTab(t)}>
                {t === 'emojis' ? 'Emojis' : t === 'stickers' ? 'Stickers' : 'GIFs'}
              </button>
            ))}
          </div>
          {trayTab === 'emojis' ? (
            <div className="chat__emojis">
              {CHAT_EMOJIS.map((em) => (
                <button key={em} type="button" className="chat__emoji-btn" onClick={() => insertEmoji(em)} aria-label={`Insert ${em}`}>
                  {em}
                </button>
              ))}
            </div>
          ) : trayTab === 'stickers' ? (
            <div className="chat__stickers">
              {CHAT_STICKERS.map((st) => (
                <button
                  key={st.id}
                  type="button"
                  className="chat__sticker-btn"
                  onClick={() => {
                    chat.sendSticker(st.id, replyTo);
                    setReplyTo(null);
                    setEmojiOpen(false);
                  }}
                >
                  <span className={cx('sticker__emoji', `sticker--${st.anim}`)} aria-hidden="true">
                    {st.emoji}
                  </span>
                  <span>{st.label}</span>
                </button>
              ))}
            </div>
          ) : (
            <div className="chat__gifs">
              <div className="chat__gif-row">
                <input
                  type="url"
                  className="input chat__gif-input"
                  placeholder="Paste any GIF link (https://...)"
                  value={gifUrl}
                  onChange={(e) => setGifUrl(e.target.value)}
                />
                <Button
                  size="sm"
                  variant="primary"
                  disabled={!gifUrl.trim()}
                  onClick={() => {
                    const u = gifUrl.trim();
                    if (!/^https?:\/\/.+/i.test(u)) {
                      toast.error('Enter a valid https:// GIF link.');
                      return;
                    }
                    chat.sendGif(u, replyTo);
                    setReplyTo(null);
                    setGifUrl('');
                    setEmojiOpen(false);
                  }}
                >
                  Send
                </Button>
              </div>
              <Button size="sm" variant="glass" onClick={() => gifFiles.current?.click()}>
                Upload GIF from device
              </Button>
              <input
                ref={gifFiles}
                type="file"
                accept="image/gif"
                hidden
                onChange={(e) => {
                  void onFile(e.target.files?.[0]);
                  e.target.value = '';
                  setEmojiOpen(false);
                }}
              />
            </div>
          )}
        </div>
      ) : null}

      {replyTo || editing ? (
        <div className="chat__banner" role="status">
          <Icon name={editing ? 'pencil' : 'reply'} size={16} />
          <div className="grow truncate">
            <strong>{editing ? 'Editing message' : `Replying to ${replyTo!.senderId === me ? 'yourself' : partnerFirst}`}</strong>
            <span className="truncate">{editing ? editing.text : replyPreviewText(replyTo!)}</span>
          </div>
          <button
            type="button"
            className="chat__banner-close"
            aria-label={editing ? 'Cancel editing' : 'Cancel reply'}
            onClick={() => {
              if (editing) {
                setEditing(null);
                setText('');
              }
              setReplyTo(null);
            }}
          >
            ✕
          </button>
        </div>
      ) : null}

      {voice.active ? (
        <div className="chat__compose chat__compose--rec" role="group" aria-label="Recording voice note">
          <IconButton icon="trash" label="Discard recording" onClick={voice.cancel} />
          <span className="rec">
            <i aria-hidden="true" />
            Recording {clock(voice.seconds)}
          </span>
          <IconButton icon="send" label="Send voice note" tone="glass" round className="chat__send" onClick={() => void sendVoice()} />
        </div>
      ) : (
        <form
          className="chat__compose"
          onSubmit={(e) => {
            e.preventDefault();
            submit();
          }}
        >
          <IconButton
            icon="sparkles"
            label="Icebreakers"
            on={ice}
            aria-pressed={ice}
            onClick={() => {
              setIce((v) => !v);
              setEmojiOpen(false);
            }}
          />
          <IconButton
            icon="smile"
            label="Emojis"
            on={emojiOpen}
            aria-pressed={emojiOpen}
            onClick={() => {
              setEmojiOpen((v) => !v);
              setIce(false);
            }}
          />
          <IconButton icon="image" label="Send a photo" onClick={() => files.current?.click()} />
          <input
            ref={files}
            type="file"
            accept="image/*"
            hidden
            onChange={(e) => {
              void onFile(e.target.files?.[0]);
              e.target.value = '';
            }}
          />
          <textarea
            ref={field}
            className="chat__input"
            rows={1}
            value={text}
            maxLength={MESSAGE_MAX}
            placeholder={`Message ${partner.name.split(' ')[0]}`}
            aria-label={`Message ${partner.name}`}
            enterKeyHint="send"
            onChange={(e) => onChange(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === 'Enter' && !e.shiftKey && !coarse && !e.nativeEvent.isComposing) {
                e.preventDefault();
                submit();
              }
            }}
          />
          {text.trim() || !voice.supported ? (
            <IconButton icon="send" label="Send message" tone="glass" round className="chat__send" type="submit" disabled={!text.trim() || !connected} />
          ) : (
            <IconButton icon="mic" label="Record a voice note" tone="glass" round className="chat__send" onClick={() => void voice.start()} />
          )}
        </form>
      )}

      <Modal open={!!photo} onClose={() => setPhoto(null)} title="Photo" wide>
        {photo ? <RevealImage className="lightbox" src={photo} alt="Shared photo, full size" /> : null}
      </Modal>
    </section>
  );
}

/** The floating chat icon. It only exists while you're paired, and opens the conversation over any screen. */
export function ChatDock() {
  const { pair, chatOpen, setChatOpen } = useLive();
  const { unread } = useChatState();
  const fab = useRef<HTMLButtonElement>(null);
  const dock = useRef<HTMLDivElement>(null);
  const mobile = useMedia('(max-width: 860px)');

  useEffect(() => {
    const viewport = window.visualViewport;
    const element = dock.current;
    if (!chatOpen || !mobile || !viewport || !element) return;
    const sync = () => {
      element.style.setProperty('--chat-top', `${viewport.offsetTop}px`);
      element.style.setProperty('--chat-height', `${viewport.height}px`);
    };
    sync();
    viewport.addEventListener('resize', sync);
    viewport.addEventListener('scroll', sync);
    return () => {
      viewport.removeEventListener('resize', sync);
      viewport.removeEventListener('scroll', sync);
      element.style.removeProperty('--chat-top');
      element.style.removeProperty('--chat-height');
    };
  }, [chatOpen, mobile]);
  const wasOpen = useRef(false);

  useEffect(() => {
    if (wasOpen.current && !chatOpen) fab.current?.focus({ preventScroll: true });
    wasOpen.current = chatOpen;
  }, [chatOpen]);

  if (!pair) return null;
  return (
    <div ref={dock} className={cx('dock', chatOpen && 'dock--open')}>
      <ChatPanel open={chatOpen} />
      <button
        ref={fab}
        type="button"
        className="dock__fab"
        aria-label={chatOpen ? 'Close chat' : unread > 0 ? `Open chat with ${pair.partner.name}, ${unread} unread` : `Open chat with ${pair.partner.name}`}
        aria-expanded={chatOpen}
        onClick={() => setChatOpen(!chatOpen)}
      >
        <Icon name={chatOpen ? 'x' : 'chat'} size={26} />
        {!chatOpen && unread > 0 ? <Badge count={unread} /> : null}
      </button>
    </div>
  );
}
