import type { Server } from 'socket.io';
import type { ClientToServerEvents, ServerToClientEvents } from '@f2s/shared';

export interface SocketData {
  userId: string;
  initialPairId: string | null;
  /** Resolves once the socket has joined its user and pair rooms. */
  ready: Promise<unknown>;
}

export type PairzeeServer = Server<ClientToServerEvents, ServerToClientEvents, Record<string, never>, SocketData>;

let io: PairzeeServer | null = null;
const pairEndedHooks: Array<(pairId: string) => void> = [];

export const setIO = (server: PairzeeServer) => {
  io = server;
};
export const getIO = (): PairzeeServer => {
  if (!io) throw new Error('Socket.IO has not been initialised');
  return io;
};

type Args<E extends keyof ServerToClientEvents> = Parameters<ServerToClientEvents[E]>;

export function emitToUser<E extends keyof ServerToClientEvents>(userId: string, event: E, ...args: Args<E>) {
  (io?.to(`user:${userId}`) as unknown as { emit: (e: string, ...a: unknown[]) => void } | undefined)?.emit(event, ...args);
}

export function emitToPair<E extends keyof ServerToClientEvents>(pairId: string, event: E, ...args: Args<E>) {
  (io?.to(`pair:${pairId}`) as unknown as { emit: (e: string, ...a: unknown[]) => void } | undefined)?.emit(event, ...args);
}

export async function isUserOnline(userId: string): Promise<boolean> {
  if (!io) return false;
  const sockets = await io.in(`user:${userId}`).fetchSockets();
  return sockets.length > 0;
}

export function joinPairRoom(userId: string, pairId: string) {
  io?.in(`user:${userId}`).socketsJoin(`pair:${pairId}`);
}
export function leavePairRoom(userId: string, pairId: string) {
  io?.in(`user:${userId}`).socketsLeave(`pair:${pairId}`);
}

/** Realtime modules register cleanup (games, board, calls…) to run when a pair ends. */
export const onPairEnded = (cb: (pairId: string) => void) => {
  pairEndedHooks.push(cb);
};
export const runPairEndedHooks = (pairId: string) => {
  for (const cb of pairEndedHooks) {
    try {
      cb(pairId);
    } catch {
      /* hooks must never block teardown */
    }
  }
};
