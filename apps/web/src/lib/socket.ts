import { io, type Socket } from 'socket.io-client';
import type { ClientToServerEvents, ServerToClientEvents } from '@f2s/shared';
import { endpoints } from './api';

export type ApiSocket = Socket<ServerToClientEvents, ClientToServerEvents>;

const API_URL = (import.meta.env.VITE_API_URL ?? '').replace(/\/$/, '');

/**
 * `auth` is a function, so every (re)connect fetches a fresh short-lived socket token:
 * a laptop that slept for an hour reconnects cleanly instead of failing on an expired one.
 */
export function createApiSocket(): ApiSocket {
  return io(API_URL || undefined, {
    withCredentials: true,
    transports: ['websocket', 'polling'],
    reconnectionDelay: 500,
    reconnectionDelayMax: 4000,
    auth: (cb) => {
      endpoints
        .socketToken()
        .then((r) => cb({ token: r.token }))
        .catch(() => cb({ token: '' }));
    },
  });
}

/** Promise wrapper for events that take an acknowledgement. */
export function ask<T = void>(socket: ApiSocket, event: string, payload?: unknown, timeoutMs = 8000): Promise<T> {
  return new Promise<T>((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('That took too long. Check your connection.')), timeoutMs);
    const ack = (res: { ok: boolean; data?: T; error?: string }) => {
      clearTimeout(timer);
      if (res?.ok) resolve(res.data as T);
      else reject(new Error(res?.error ?? 'Something went wrong. Please try again.'));
    };
    const raw = socket as unknown as { emit: (...args: unknown[]) => void };
    if (payload === undefined) raw.emit(event, ack);
    else raw.emit(event, payload, ack);
  });
}
