import type { Server as HttpServer } from 'node:http';
import { createAdapter } from '@socket.io/redis-adapter';
import { Redis } from 'ioredis';
import { Server } from 'socket.io';
import { env } from '../config/env';
import { logger } from '../config/logger';
import { closeWorkerSession } from '../lib/browserWorker';
import { verifySocketToken } from '../lib/tokens';
import { profilePhotoRequired } from '../lib/profile-face-policy';
import { User } from '../models/User';
import { onPairEnded, setIO, type PairzeeServer } from './bus';
import { registerCalls, initCalls } from './calls';
import { registerChat } from './chat';
import { forgetPair, pairRoom, userRoom, type PairzeeSocket } from './context';
import { initGames, registerGames } from './games';
import { registerPresence } from './presence';
import { initShared, registerShared } from './shared';

/**
 * Realtime layer. Presence, chat, notifications and signalling fan out through the Redis adapter when
 * REDIS_URL is set. Games, calls, the whiteboard and watch-together keep their live state in this
 * process's memory, so route both people of a pair to the same instance (see README → Scaling).
 */
export async function initRealtime(server: HttpServer) {
  const io: PairzeeServer = new Server(server, {
    cors: { origin: env.clientOrigins, credentials: true },
    maxHttpBufferSize: 200_000,
    pingInterval: 20_000,
    pingTimeout: 20_000,
    connectTimeout: 10_000,
  });

  const redis: Redis[] = [];
  if (env.REDIS_URL) {
    const pub = new Redis(env.REDIS_URL, { maxRetriesPerRequest: null });
    const sub = pub.duplicate();
    pub.on('error', (err) => logger.error({ err }, 'redis pub error'));
    sub.on('error', (err) => logger.error({ err }, 'redis sub error'));
    io.adapter(createAdapter(pub, sub));
    redis.push(pub, sub);
    logger.info('Socket.IO Redis adapter enabled');
  }
  setIO(io);

  initCalls();
  initGames();
  initShared();
  onPairEnded((pairId) => {
    forgetPair(pairId);
    void closeWorkerSession(pairId);
  });

  // Handshake: a short-lived socket token (minted by GET /api/auth/socket-token).
  io.use((socket, next) => {
    void (async () => {
      try {
        const token = (socket.handshake.auth as { token?: unknown } | undefined)?.token;
        if (typeof token !== 'string') return next(new Error('UNAUTHENTICATED'));
        const { sub } = verifySocketToken(token);
        const user = await User.findById(sub).select('pairId photos.faceCheckRevision').lean();
        if (!user) return next(new Error('UNAUTHENTICATED'));
        if (profilePhotoRequired(user)) return next(new Error('PROFILE_PHOTO_REQUIRED'));
        socket.data.userId = sub;
        socket.data.initialPairId = user.pairId ? String(user.pairId) : null;
        next();
      } catch {
        next(new Error('UNAUTHENTICATED'));
      }
    })();
  });

  io.on('connection', (rawSocket) => {
    const socket = rawSocket as PairzeeSocket;
    const { userId, initialPairId } = socket.data;

    socket.data.ready = Promise.all([
      socket.join(userRoom(userId)),
      initialPairId ? socket.join(pairRoom(initialPairId)) : undefined,
    ]);

    registerPresence(io, socket);
    registerChat(socket);
    registerCalls(io, socket);
    registerGames(io, socket);
    registerShared(socket);
  });

  return {
    io,
    async close() {
      await new Promise<void>((resolve) => void io.close(() => resolve()));
      await Promise.all(redis.map((r) => r.quit().catch(() => undefined)));
    },
  };
}
