const LAST_ACTIVE_WRITE_MS = 10_000;
const MAX_ACTIVE_WRITES = 64;

type ActiveWrite = (observed: Date, current: Date) => Promise<unknown>;

/** Presence is advisory: coalesce bursts without blocking, caching, or weakening auth. */
export function makeActivityHeartbeat(onError: () => void) {
  const inFlight = new Set<string>();
  return (userId: string, lastActive: Date, now: Date, write: ActiveWrite) => {
    if (now.getTime() - lastActive.getTime() <= LAST_ACTIVE_WRITE_MS ||
      inFlight.has(userId) || inFlight.size >= MAX_ACTIVE_WRITES) return;
    inFlight.add(userId);
    void Promise.resolve()
      .then(() => write(lastActive, now))
      .catch(onError)
      .finally(() => inFlight.delete(userId));
  };
}
