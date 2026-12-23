import type {
  Gender,
  GameType,
  MessageKind,
  MoodId,
  NotificationType,
  ReactionKind,
  VerificationStatus,
} from './constants.js';
import type { GameSnapshot } from './games/index.js';

/* ------------------------------------------------------------------ */
/* Generic                                                             */
/* ------------------------------------------------------------------ */

export interface ApiErrorBody {
  error: { code: string; message: string; details?: unknown };
}

export type AckResult<T> = [T] extends [never]
  ? { ok: true } | { ok: false; error: string }
  : { ok: true; data: T } | { ok: false; error: string };

/** Socket.IO acknowledgement callback. `Ack` carries no data; `Ack<T>` carries `data: T` on success. */
export type Ack<T = never> = (res: AckResult<T>) => void;

/* ------------------------------------------------------------------ */
/* Users & profiles                                                    */
/* ------------------------------------------------------------------ */

export interface PhotoDTO {
  publicId: string;
  width: number;
  height: number;
  /** 3:4 card crop, face-aware. */
  url: string;
  /** Small square for avatars. */
  thumb: string;
  /** Large, aspect-preserved. */
  full: string;
}

export interface UserLite {
  id: string;
  name: string;
  photo: PhotoDTO | null;
  verified: boolean;
}

export interface MeDTO {
  id: string;
  email: string;
  name: string;
  dob: string | null;
  age: number | null;
  gender: Gender | null;
  lookingFor: Gender[];
  interests: string[];
  bio: string;
  city: string;
  hasLocation: boolean;
  photos: PhotoDTO[];
  mood: MoodId | null;
  onboarded: boolean;
  profilePhotoRequired?: boolean;
  discoverable: boolean;
  pairId: string | null;
  inviteCode: string;
  verification: { status: VerificationStatus };
  settings: { dnd: boolean };
  role: 'user' | 'admin';
  hasPassword: boolean;
  createdAt: string;
}

export interface ProfileDTO {
  id: string;
  name: string;
  age: number;
  gender: Gender;
  bio: string;
  city: string;
  interests: string[];
  photos: PhotoDTO[];
  mood: MoodId | null;
  online: boolean;
  verified: boolean;
  distanceKm: number | null;
  compat: number;
  sharedInterests: string[];
  /** Pair-request relation between the viewer and this person. */
  relation: 'none' | 'sent' | 'received';
  reaction: ReactionKind | null;
}

export interface DiscoverPage {
  items: ProfileDTO[];
  nextCursor: string | null;
  locationMissing: boolean;
}

export interface DiscoverFilters {
  gender: Gender[];
  interests: string[];
  ageMin: number;
  ageMax: number;
  distance: number | null;
  online: boolean;
  verified: boolean;
}

/* ------------------------------------------------------------------ */
/* Pairing                                                             */
/* ------------------------------------------------------------------ */

export interface PairDTO {
  id: string;
  createdAt: string;
  partner: {
    id: string;
    name: string;
    age: number | null;
    photo: PhotoDTO | null;
    online: boolean;
    verified: boolean;
    mood: MoodId | null;
    interests: string[];
  };
  stats: {
    games: number;
    myWins: number;
    partnerWins: number;
    streak: { holder: 'me' | 'partner' | null; count: number };
  };
}

export interface PairRequestDTO {
  id: string;
  direction: 'incoming' | 'outgoing';
  user: UserLite & { age: number | null; city: string };
  message: string;
  createdAt: string;
}

export interface NotificationDTO {
  id: string;
  type: NotificationType;
  actor: UserLite | null;
  data: { requestId?: string; message?: string; reaction?: ReactionKind; pairId?: string; inviteeName?: string; matchId?: string; expiresAt?: number | string };
  readAt: string | null;
  createdAt: string;
}

export interface NotificationList {
  items: NotificationDTO[];
  unread: number;
  /** Seconds until an inbox row expires, measured from its createdAt. */
  retentionSeconds?: number;
}

/* ------------------------------------------------------------------ */
/* Chat                                                                */
/* ------------------------------------------------------------------ */

export interface ReplyRef {
  id: string;
  senderId: string | null;
  kind: MessageKind;
  text: string;
}

export interface MessageDTO {
  id: string;
  pairId: string;
  senderId: string | null;
  kind: MessageKind;
  text: string;
  replyTo?: ReplyRef | null;
  /** Verified ID within this message's pair; never a copy of quoted content. */
  replyToId?: string;
  editedAt?: string | null;
  reactions?: Record<string, string[]>;
  media?: {
    kind: 'image' | 'voice';
    publicId: string;
    url: string;
    width?: number;
    height?: number;
    duration?: number;
  };
  game?: { type: GameType; status: 'pending' | 'accepted' | 'declined' };
  clientId?: string;
  createdAt: string;
  readAt: string | null;
}

export interface MessagePage {
  items: MessageDTO[];
  hasMore: boolean;
  unread: number;
}

export type ChatSendPayload =
  | { kind: 'text'; text: string; clientId?: string; replyTo?: ReplyRef | null }
  | { kind: 'sticker'; text: string; clientId?: string; replyTo?: ReplyRef | null }
  | { kind: 'gif'; text: string; clientId?: string; replyTo?: ReplyRef | null }
  | { kind: 'image'; media: { publicId: string; width: number; height: number }; clientId?: string; replyTo?: ReplyRef | null }
  | { kind: 'voice'; media: { publicId: string; duration: number }; clientId?: string; replyTo?: ReplyRef | null };

/* ------------------------------------------------------------------ */
/* Uploads                                                             */
/* ------------------------------------------------------------------ */

export interface UploadSignature {
  uploadUrl: string;
  /** Append every entry to the multipart body alongside `file`. */
  fields: Record<string, string | number>;
}

/* ------------------------------------------------------------------ */
/* Calls / games / board / watch                                       */
/* ------------------------------------------------------------------ */

export type CallMode = 'audio' | 'video';
export type CallEndReason = 'ended' | 'declined' | 'cancelled' | 'missed' | 'failed' | 'disconnected';

export type SignalData =
  | { kind: 'offer'; sdp: string }
  | { kind: 'answer'; sdp: string }
  | { kind: 'restart' }
  | {
    kind: 'candidate';
    candidate: { candidate: string; sdpMid?: string | null; sdpMLineIndex?: number | null; usernameFragment?: string | null };
  };

export interface IceConfig {
  iceServers: Array<{ urls: string | string[]; username?: string; credential?: string }>;
}

export interface GameInviteDTO {
  game: GameType;
  by: string;
  at: number;
  inviteId?: string;
}

export type BoardBrush = 'pen' | 'marker' | 'neon' | 'eraser';

export interface StrokeChunk {
  id: string;
  color: string;
  size: number;
  /** Normalised 0..1 in both axes. */
  points: Array<[number, number]>;
  kind?: 'stroke' | 'fill';
  brush?: BoardBrush;
  by?: string;
  done?: boolean;
}

export interface WatchState {
  videoId: string | null;
  playing: boolean;
  /** Playback position in seconds at `updatedAt`. */
  position: number;
  updatedAt: number;
  by: string | null;
  serverTime: number;
}

export interface PairLiveActivity {
  pairId: string;
  from: string;
  source: string;
  kind: 'watch' | 'draw';
  active: boolean;
}

/* ------------------------------------------------------------------ */
/* Socket.IO contracts (API)                                           */
/* ------------------------------------------------------------------ */

export interface ServerToClientEvents {
  'notification:new': (n: NotificationDTO) => void;
  'free_together:update': (p: { pairId: string }) => void;
  'discover:mutual-likes-changed': () => void;
  'pair:started': (p: PairDTO) => void;
  'pair:ended': (p: { by: string | null }) => void;
  'pair:stats': (s: PairDTO['stats']) => void;
  'presence:update': (p: { userId: string; online: boolean }) => void;
  'partner:mood': (p: { userId: string; mood: MoodId | null }) => void;

  'chat:message': (m: MessageDTO) => void;
  'chat:message:update': (m: MessageDTO) => void;
  'chat:message:patch': (p: { id: string; senderId: string; text: string; editedAt: string }) => void;
  'chat:message:delete': (p: { id: string; senderId: string }) => void;
  'chat:message:react': (p: { id: string; userId: string; emoji: string; reaction?: string | null; pairId?: string }) => void;
  'chat:typing': (p: { userId: string; typing: boolean; pairId?: string }) => void;
  'chat:read': (p: { userId: string; upTo: string; at: string; pairId?: string }) => void;

  'call:incoming': (p: { mode: CallMode; from: string; callId?: string }) => void;
  'call:accepted': () => void;
  'call:signal': (d: SignalData) => void;
  'call:media': (p: { audio: boolean; video: boolean }) => void;
  'call:hold': (p: { callId: string; systemHold: boolean }) => void;
  'call:ended': (p: { reason: CallEndReason; by: string | null; durationSec: number }) => void;

  'emoji:burst': (p: { id: string; emoji: string; from: string }) => void;

  'game:invite': (p: GameInviteDTO) => void;
  'game:invite:resolved': (p: { accepted: boolean }) => void;
  'game:state': (g: GameSnapshot) => void;
  'game:closed': (p: { by: string | null }) => void;

  'board:stroke': (c: StrokeChunk) => void;
  'board:undo': (p: { id: string }) => void;
  'board:clear': () => void;

  'pair:live-activity': (p: PairLiveActivity) => void;
  'watch:state': (s: WatchState) => void;
}

export interface ClientToServerEvents {
  'presence:ping': () => void;

  'chat:send': (p: ChatSendPayload, ack: Ack<MessageDTO>) => void;
  'chat:edit': (p: { id: string; text: string }) => void;
  'chat:delete': (p: { id: string }) => void;
  'chat:react': (p: { id: string; emoji: string }) => void;
  'chat:typing': (p: { typing: boolean }) => void;
  'chat:read': (p: { upTo: string }) => void;

  'call:invite': (p: { mode: CallMode }, ack: Ack) => void;
  'call:ring-shown': (p: { callId: string }) => void;
  'call:accept': (ack: Ack) => void;
  'call:respond-native': (data: { callId: string; answer: boolean }, ack: Ack) => void;
  'call:end': () => void;
  'call:signal': (d: SignalData) => void;
  'call:media': (p: { audio: boolean; video: boolean }) => void;
  'call:hold': (p: { callId: string; systemHold: boolean }) => void;

  'emoji:send': (p: { emoji: string }) => void;

  'game:sync': (ack: Ack<{ session: GameSnapshot | null; invite: GameInviteDTO | null }>) => void;
  'game:invite': (p: { game: GameType }, ack: Ack) => void;
  'game:respond': (p: { accept: boolean; inviteId?: string }, ack: Ack) => void;
  'game:move': (p: { move: unknown }, ack: Ack) => void;
  'game:rematch': (ack: Ack) => void;
  'game:quit': () => void;
  'pong:input': (p: { dir: number }) => void;

  'board:sync': (ack: Ack<StrokeChunk[]>) => void;
  'board:stroke': (c: StrokeChunk) => void;
  'board:undo': () => void;
  'board:clear': () => void;

  'watch:activity': (p: { pairId: string; videoId: string; active: boolean }) => void;
  'watch:sync': (ack: Ack<WatchState>) => void;
  'watch:load': (p: { videoId: string }) => void;
  'watch:play': (p: { position: number }) => void;
  'watch:pause': (p: { position: number }) => void;
  'watch:seek': (p: { position: number }) => void;
}

/* ------------------------------------------------------------------ */
/* Socket.IO contracts (browser worker)                                */
/* ------------------------------------------------------------------ */

export interface BrowserState {
  url: string;
  title: string;
  loading: boolean;
  canGoBack: boolean;
  canGoForward: boolean;
  controllerId: string;
  viewers: string[];
  width: number;
  height: number;
}

export interface MouseInput {
  type: 'move' | 'down' | 'up' | 'wheel';
  x: number;
  y: number;
  button?: 'left' | 'middle' | 'right';
  dx?: number;
  dy?: number;
}

export interface BrowserServerToClient {
  frame: (jpeg: ArrayBuffer) => void;
  state: (s: BrowserState) => void;
  cursor: (p: { x: number; y: number; by: string }) => void;
  'control:requested': (p: { by: string }) => void;
  'control:declined': () => void;
  notice: (p: { message: string }) => void;
  closed: (p: { reason: string }) => void;
}

export interface BrowserClientToServer {
  'nav:go': (p: { url: string }) => void;
  'nav:back': () => void;
  'nav:forward': () => void;
  'nav:reload': () => void;
  'input:mouse': (p: MouseInput) => void;
  'input:key': (p: { type: 'down' | 'up'; key: string }) => void;
  'input:text': (p: { text: string }) => void;
  cursor: (p: { x: number; y: number }) => void;
  'control:pass': () => void;
  'control:request': () => void;
  'control:respond': (p: { accept: boolean }) => void;
}

export interface BrowserSessionResponse {
  url: string;
  token: string;
}
