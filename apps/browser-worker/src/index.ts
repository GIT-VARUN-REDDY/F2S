import { createServer } from 'node:http';
import { timingSafeEqual } from 'node:crypto';
import jwt from 'jsonwebtoken';
import { Server, type Socket } from 'socket.io';
import type { Browser } from 'playwright-core';
import type { BrowserClientToServer, BrowserServerToClient, BrowserState } from '@twyne/shared';
import { config } from './config';
import { BrowserSession, launchBrowser, type NavState } from './session';

interface Claims {
  pid: string;
  members: [string, string];
  names: Record<string, string>;
}
interface SocketData {
  userId: string;
  claims: Claims;
}
type WSocket = Socket<BrowserClientToServer, BrowserServerToClient, Record<string, never>, SocketData>;

/** Everything about one pair's shared browser: the Chromium session plus who is in the room. */
interface Room {
  pid: string;
  members: [string, string];
  session: BrowserSession;
  controllerId: string;
  viewers: Map<string, number>; // userId → open sockets
  emptyTimer: NodeJS.Timeout | null;
}

const log = (level: 'info' | 'warn' | 'error', msg: string, extra?: unknown) =>
  console[level === 'info' ? 'log' : level](JSON.stringify({ level, msg, ...(extra ? { extra } : {}), t: new Date().toISOString() }));

const rooms = new Map<string, Room>();
const creating = new Map<string, Promise<Room>>();
let browserPromise: Promise<Browser> | null = null;

const getBrowser = () => {
  browserPromise ??= launchBrowser({ noSandbox: config.CHROMIUM_NO_SANDBOX }).then((b) => {
    b.on('disconnected', () => {
      log('error', 'chromium disconnected');
      browserPromise = null;
      for (const r of rooms.values()) void destroyRoom(r.pid, 'browser-restarted');
    });
    return b;
  });
  return browserPromise;
};

function safeEqual(a: string, b: string) {
  const x = Buffer.from(a);
  const y = Buffer.from(b);
  return x.length === y.length && timingSafeEqual(x, y);
}

/* ------------------------------------------------------------------ */
/* HTTP: health + internal control                                      */
/* ------------------------------------------------------------------ */

const http = createServer((req, res) => {
  const url = new URL(req.url ?? '/', 'http://x');
  if (req.method === 'GET' && url.pathname === '/healthz') {
    res.writeHead(200, { 'content-type': 'application/json' }).end(JSON.stringify({ ok: true, sessions: rooms.size }));
    return;
  }
  const m = url.pathname.match(/^\/internal\/sessions\/([a-f\d]{24})\/close$/i);
  if (req.method === 'POST' && m) {
    const secret = String(req.headers['x-worker-secret'] ?? '');
    if (!safeEqual(secret, config.WORKER_SHARED_SECRET)) {
      res.writeHead(403).end();
      return;
    }
    void destroyRoom(m[1]!, 'pair-ended').then(() => res.writeHead(200).end('{"ok":true}'));
    return;
  }
  res.writeHead(404).end();
});

const io = new Server<BrowserClientToServer, BrowserServerToClient, Record<string, never>, SocketData>(http, {
  cors: { origin: config.origins, credentials: false },
  maxHttpBufferSize: 100_000,
  pingInterval: 15_000,
  pingTimeout: 15_000,
  perMessageDeflate: false, // JPEG frames are already compressed; deflate only adds latency
});

io.use((socket, next) => {
  try {
    const token = (socket.handshake.auth as { token?: unknown })?.token;
    if (typeof token !== 'string') throw new Error('no token');
    const p = jwt.verify(token, config.WORKER_SHARED_SECRET, {
      algorithms: ['HS256'],
      audience: 'twyne-browser-worker',
    }) as jwt.JwtPayload & Partial<Claims>;
    const members = p.members;
    if (typeof p.sub !== 'string' || typeof p.pid !== 'string' || !Array.isArray(members) || members.length !== 2 || !members.includes(p.sub)) {
      throw new Error('bad claims');
    }
    socket.data.userId = p.sub;
    socket.data.claims = { pid: p.pid, members: members as [string, string], names: p.names ?? {} };
    next();
  } catch {
    next(new Error('UNAUTHENTICATED'));
  }
});

/* ------------------------------------------------------------------ */
/* Rooms                                                                */
/* ------------------------------------------------------------------ */

const stateOf = (r: Room): BrowserState => ({
  ...r.session.nav,
  controllerId: r.controllerId,
  viewers: [...r.viewers.keys()],
  width: r.session.width,
  height: r.session.height,
});
const pushState = (r: Room) => io.to(r.pid).emit('state', stateOf(r));

async function openRoom(claims: Claims, firstUser: string): Promise<Room> {
  if (rooms.size >= config.MAX_SESSIONS) throw new Error('CAPACITY');
  const browser = await getBrowser();
  let room!: Room;
  const session = new BrowserSession(browser, {
    allowPrivate: config.ALLOW_PRIVATE_NETWORK,
    jpegQuality: config.JPEG_QUALITY,
    // Volatile: if a viewer's connection is behind, drop frames instead of queueing them — that is what keeps latency flat.
    onFrame: (jpeg) => io.to(claims.pid).volatile.emit('frame', jpeg as unknown as ArrayBuffer),
    onNav: (_nav: NavState) => room && pushState(room),
    onNotice: (message) => io.to(claims.pid).emit('notice', { message }),
    onClosed: (reason) => {
      if (rooms.get(claims.pid) === room) void destroyRoom(claims.pid, reason);
    },
  });
  room = { pid: claims.pid, members: claims.members, session, controllerId: firstUser, viewers: new Map(), emptyTimer: null };
  await session.start();
  rooms.set(claims.pid, room);
  log('info', 'session opened', { pid: claims.pid, active: rooms.size });
  return room;
}

async function getRoom(claims: Claims, userId: string): Promise<Room> {
  const existing = rooms.get(claims.pid);
  if (existing) return existing;
  let p = creating.get(claims.pid);
  if (!p) {
    p = openRoom(claims, userId).finally(() => creating.delete(claims.pid));
    creating.set(claims.pid, p);
  }
  return p;
}

async function destroyRoom(pid: string, reason: string) {
  const room = rooms.get(pid);
  if (!room) return;
  rooms.delete(pid);
  if (room.emptyTimer) clearTimeout(room.emptyTimer);
  io.to(pid).emit('closed', { reason });
  io.in(pid).disconnectSockets(true);
  await room.session.close(reason).catch(() => undefined);
  log('info', 'session closed', { pid, reason, active: rooms.size });
}

/* Close sessions nobody has touched for a while, even if someone left a tab open. */
setInterval(() => {
  const cutoff = Date.now() - config.IDLE_MINUTES * 60_000;
  for (const r of rooms.values()) if (r.session.lastInputAt < cutoff) void destroyRoom(r.pid, 'idle');
}, 60_000).unref();

/* ------------------------------------------------------------------ */
/* Sockets                                                              */
/* ------------------------------------------------------------------ */

function bucket(perSecond: number, burst: number) {
  let tokens = burst;
  let at = Date.now();
  return () => {
    const now = Date.now();
    tokens = Math.min(burst, tokens + ((now - at) / 1000) * perSecond);
    at = now;
    if (tokens < 1) return false;
    tokens -= 1;
    return true;
  };
}

io.on('connection', (rawSocket) => {
  const socket = rawSocket as WSocket;
  const { userId, claims } = socket.data;
  const allowInput = bucket(400, 600);
  const allowNav = bucket(4, 8);
  const allowCursor = bucket(40, 60);

  void (async () => {
    let room: Room;
    try {
      room = await getRoom(claims, userId);
    } catch (err) {
      const full = (err as Error).message === 'CAPACITY';
      if (!full) log('error', 'could not open session', { err: String(err) });
      socket.emit('closed', { reason: full ? 'capacity' : 'unavailable' });
      socket.disconnect(true);
      return;
    }

    await socket.join(room.pid);
    // The socket may have dropped while Chromium was still starting; don't register a ghost viewer.
    if (socket.disconnected) return;
    if (room.emptyTimer) {
      clearTimeout(room.emptyTimer);
      room.emptyTimer = null;
    }
    room.viewers.set(userId, (room.viewers.get(userId) ?? 0) + 1);
    if (room.viewers.size === 1) void room.session.setStreaming(true);
    if (!room.viewers.has(room.controllerId)) room.controllerId = userId;

    socket.emit('state', stateOf(room));
    if (room.session.lastFrame) socket.emit('frame', room.session.lastFrame as unknown as ArrayBuffer);
    pushState(room);

    const isController = () => room.controllerId === userId;
    const other = () => room.members.find((m) => m !== userId)!;

    socket.on('nav:go', (p) => {
      if (isController() && allowNav() && typeof p?.url === 'string') void room.session.go(p.url);
    });
    socket.on('nav:back', () => isController() && allowNav() && void room.session.back());
    socket.on('nav:forward', () => isController() && allowNav() && void room.session.forward());
    socket.on('nav:reload', () => isController() && allowNav() && void room.session.reload());

    socket.on('input:mouse', (p) => {
      if (!isController() || !allowInput() || !p || typeof p.type !== 'string') return;
      void room.session.mouse(p);
      // Chromium doesn't draw a cursor into the stream, so mirror the driver's pointer for the viewer.
      if (p.type === 'move' && allowCursor()) socket.to(room.pid).volatile.emit('cursor', { x: p.x, y: p.y, by: userId });
    });
    socket.on('input:key', (p) => {
      if (isController() && allowInput() && (p?.type === 'down' || p?.type === 'up') && typeof p.key === 'string') {
        void room.session.key(p.type, p.key);
      }
    });
    socket.on('input:text', (p) => {
      if (isController() && allowInput() && typeof p?.text === 'string') void room.session.text(p.text);
    });

    socket.on('cursor', (p) => {
      if (!isController() && allowCursor() && Number.isFinite(p?.x) && Number.isFinite(p?.y)) {
        socket.to(room.pid).volatile.emit('cursor', { x: p.x, y: p.y, by: userId });
      }
    });

    /* Control handoff: the driver can pass; the viewer can ask, and the driver decides. */
    socket.on('control:pass', () => {
      if (!isController() || !room.viewers.has(other())) return;
      room.controllerId = other();
      pushState(room);
    });
    socket.on('control:request', () => {
      if (isController()) return;
      io.to(room.pid).emit('control:requested', { by: userId });
    });
    socket.on('control:respond', (p) => {
      if (!isController()) return;
      if (p?.accept && room.viewers.has(other())) {
        room.controllerId = other();
        pushState(room);
      } else {
        io.to(room.pid).emit('control:declined');
      }
    });

    socket.on('disconnect', () => {
      const left = (room.viewers.get(userId) ?? 1) - 1;
      if (left > 0) room.viewers.set(userId, left);
      else room.viewers.delete(userId);

      if (!room.viewers.has(room.controllerId)) {
        const next = [...room.viewers.keys()][0];
        if (next) room.controllerId = next;
      }
      if (room.viewers.size === 0) {
        void room.session.setStreaming(false);
        // Grace period so a page reload doesn't tear the session down.
        room.emptyTimer = setTimeout(() => void destroyRoom(room.pid, 'empty'), 60_000);
      }
      pushState(room);
    });
  })();
});

http.listen(config.PORT, () => log('info', `browser worker listening on :${config.PORT}`));

async function shutdown(signal: string) {
  log('info', 'shutting down', { signal });
  const force = setTimeout(() => process.exit(1), 8000);
  force.unref();
  await Promise.all([...rooms.keys()].map((pid) => destroyRoom(pid, 'worker-shutdown')));
  const b = await browserPromise?.catch(() => null);
  await b?.close().catch(() => undefined);
  io.close();
  process.exit(0);
}
process.on('SIGTERM', () => void shutdown('SIGTERM'));
process.on('SIGINT', () => void shutdown('SIGINT'));
