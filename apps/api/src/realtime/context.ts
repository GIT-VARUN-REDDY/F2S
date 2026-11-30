import type { Socket } from 'socket.io';
import type { ClientToServerEvents, ServerToClientEvents } from '@f2s/shared';
import { Pair } from '../models/Pair';
import type { SocketData } from './bus';

export type PairzeeSocket = Socket<ClientToServerEvents, ServerToClientEvents, Record<string, never>, SocketData>;

export interface PairCtx {
  pairId: string;
  userId: string;
  partnerId: string;
}

const members = new Map<string, [string, string]>();

/** Pair membership never changes while a pair is active, so it's safe to cache for the process lifetime. */
export async function membersOf(pairId: string): Promise<[string, string] | null> {
  const hit = members.get(pairId);
  if (hit) return hit;
  const pair = await Pair.findOne({ _id: pairId, status: 'active' }).select('members').lean();
  if (!pair) return null;
  const m = pair.members.map(String) as [string, string];
  members.set(pairId, m);
  return m;
}
export const forgetPair = (pairId: string) => members.delete(pairId);

/** Rooms are joined only by the server, so a `pair:*` room on the socket proves membership. */
export function pairIdOf(socket: Pick<PairzeeSocket, 'rooms'>): string | null {
  for (const room of socket.rooms) if (room.startsWith('pair:')) return room.slice(5);
  return null;
}

export const pairRoom = (pairId: string) => `pair:${pairId}`;
export const userRoom = (userId: string) => `user:${userId}`;

/** Resolves who and where this socket is acting, or null if it isn't in an active pair. */
export async function pairCtx(socket: PairzeeSocket): Promise<PairCtx | null> {
  await socket.data.ready;
  const pairId = pairIdOf(socket);
  if (!pairId) return null;
  const m = await membersOf(pairId);
  const userId = socket.data.userId;
  if (!m || !m.includes(userId)) return null;
  return { pairId, userId, partnerId: m[0] === userId ? m[1] : m[0] };
}
