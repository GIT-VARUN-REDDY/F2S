import http from 'node:http';
import mongoose from 'mongoose';
import { createApp } from './app';
import { env } from './config/env';
import { logger } from './config/logger';
import { initRealtime } from './realtime';
import { OfflineChatDelivery, ensureOfflineChatIndexes } from './lib/chat-delivery';
import { ensureDatabaseIndexes } from './lib/database-indexes';
import { scheduleContentRetention } from './lib/content-retention';
import { startProfileFacePreflight } from './lib/profile-face-preflight';

async function main() {
  mongoose.set('strictQuery', true);
  await mongoose.connect(env.MONGODB_URI, {
    maxPoolSize: 20,
    serverSelectionTimeoutMS: 10_000,
    autoIndex: false,
  });
  logger.info('MongoDB connected');
  await Promise.all([
    // Encrypted delivery is checked separately and still fails closed if its
    // TTL/retry indexes cannot be installed. Do not check them a second time.
    ensureDatabaseIndexes(Object.values(mongoose.models).filter((model) =>
      !env.CHAT_OFFLINE_DELIVERY || model !== OfflineChatDelivery), (err, model) => {
      logger.warn({ err, model }, 'index creation failed (continuing)');
    }),
    ensureOfflineChatIndexes(),
  ]);
  const app = createApp();
  const server = http.createServer(app);
  const realtime = await initRealtime(server);
  const stopContentRetention = env.CHAT_NOTIFICATION_RETENTION_24H ? scheduleContentRetention() : undefined;

  server.listen(env.PORT, () => {
    logger.info(`Pairzee API listening on :${env.PORT} (${env.NODE_ENV})`);
    startProfileFacePreflight();
  });

  let closing = false;
  const shutdown = async (signal: string) => {
    if (closing) return;
    closing = true;
    logger.info({ signal }, 'shutting down');
    const force = setTimeout(() => process.exit(1), 10_000);
    force.unref();
    await stopContentRetention?.();
    await realtime.close().catch(() => undefined);
    await new Promise<void>((resolve) => server.close(() => resolve()));
    await mongoose.disconnect().catch(() => undefined);
    process.exit(0);
  };
  process.on('SIGTERM', () => void shutdown('SIGTERM'));
  process.on('SIGINT', () => void shutdown('SIGINT'));
  process.on('unhandledRejection', (err) => logger.error({ err }, 'unhandled rejection'));
}

main().catch((err) => {
  logger.fatal({ err }, 'failed to start');
  process.exit(1);
});
