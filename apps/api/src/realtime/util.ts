import { logger } from '../config/logger';

type Reply = { ok: true; data?: unknown } | { ok: false; error: string };

/** Calls a Socket.IO ack if the client supplied one. Never throws. */
export function reply(ack: unknown, payload: Reply) {
  if (typeof ack === 'function') {
    try {
      (ack as (p: Reply) => void)(payload);
    } catch (err) {
      logger.debug({ err }, 'ack threw');
    }
  }
}
export const succeed = (ack: unknown, data?: unknown) => reply(ack, data === undefined ? { ok: true } : { ok: true, data });
export const fail = (ack: unknown, error: string) => reply(ack, { ok: false, error });

/** Runs an async socket handler; logs failures and always answers the ack. */
export function guarded<A extends unknown[]>(name: string, fn: (...args: A) => Promise<void> | void, ackIndex?: number) {
  return (...args: A): void => {
    Promise.resolve()
      .then(() => fn(...args))
      .catch((err) => {
        logger.error({ err, event: name }, 'socket handler failed');
        if (ackIndex !== undefined) fail(args[ackIndex], 'Something went wrong. Please try again.');
      });
  };
}
