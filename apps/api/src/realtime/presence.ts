import { User } from '../models/User';
import { emitToUser, type PairzeeServer } from './bus';
import { membersOf, pairIdOf, userRoom, type PairzeeSocket } from './context';
import { guarded } from './util';

const OFFLINE_GRACE_MS = 5_000;
const PING_WRITE_MS = 30_000;

async function broadcast(userId: string, pairId: string | null, online: boolean) {
  if (!pairId) return;
  const m = await membersOf(pairId);
  const partner = m?.find((id) => id !== userId);
  if (partner) emitToUser(partner, 'presence:update', { userId, online });
}

/**
 * Online = at least one live socket. Multiple tabs count once, and a short grace period
 * absorbs page reloads and network blips so the partner's dot doesn't flicker.
 */
export function registerPresence(io: PairzeeServer, socket: PairzeeSocket) {
  const userId = socket.data.userId;
  let lastWrite = 0;

  void socket.data.ready.then(async () => {
    const sockets = await io.in(userRoom(userId)).fetchSockets();
    await User.updateOne({ _id: userId }, { $set: { isOnline: true, lastActiveAt: new Date() } });
    if (sockets.length === 1) await broadcast(userId, pairIdOf(socket), true);
  });

  socket.on(
    'presence:ping',
    guarded('presence:ping', async () => {
      const now = Date.now();
      if (now - lastWrite < PING_WRITE_MS) return;
      lastWrite = now;
      await User.updateOne({ _id: userId }, { $set: { isOnline: true, lastActiveAt: new Date() } });
    }),
  );

  // `disconnecting` still has the socket's rooms; `disconnect` doesn't.
  socket.on('disconnecting', () => {
    const pairId = pairIdOf(socket);
    setTimeout(() => {
      void (async () => {
        const remaining = await io.in(userRoom(userId)).fetchSockets();
        if (remaining.length > 0) return;
        await User.updateOne({ _id: userId }, { $set: { isOnline: false, lastActiveAt: new Date() } });
        await broadcast(userId, pairId, false);
      })().catch(() => undefined);
    }, OFFLINE_GRACE_MS).unref();
  });
}
