import http from 'node:http';
import argon2 from 'argon2';
import { User } from './models/User';
import { Pair } from './models/Pair';
import mongoose from 'mongoose';
import { createApp } from './app';
import { env } from './config/env';
import { logger } from './config/logger';
import { initRealtime } from './realtime';
import { OfflineChatDelivery, ensureOfflineChatIndexes } from './lib/chat-delivery';
import { ensureDatabaseIndexes } from './lib/database-indexes';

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
  if (env.PAIRZEE_QA_FIREBASE_PROJECT) {
    if (env.MONGODB_URI !== 'mongodb://127.0.0.1:27017/pairzee_push_qa') {
      throw new Error('QA must use its disposable loopback database');
    }
    const secret = process.env.PAIRZEE_QA_LOGIN_SECRET;
    if (!secret || secret.length < 32) throw new Error('Missing dedicated QA test password');
    const emails = ['qa-one@example.test', 'qa-two@example.test'] as const;
    const count = await User.countDocuments({ email: { $in: [...emails] } });
    if (count === 0) {
      const passwordHash = await argon2.hash(secret, { type: argon2.argon2id, memoryCost: 19456, timeCost: 2, parallelism: 1 });
      const members = await User.create(emails.map((email, index) => ({
        email, passwordHash, name: index ? 'QA Two' : 'QA One',
        dob: new Date('1998-01-01T00:00:00Z'), city: 'QA only',
        onboarded: true, discoverable: false, emailVerified: true,
      })));
      const pair = await Pair.create({ members: members.map((member) => member._id) });
      await User.updateMany({ _id: { $in: members.map((member) => member._id) } }, { $set: { pairId: pair._id } });
    } else if (count !== 2) {
      throw new Error('Incomplete test fixtures, restart staging to recreate');
    }
  }
  const app = createApp();
  const server = http.createServer(app);
  const realtime = await initRealtime(server);

  server.listen(env.PORT, () => logger.info(`Pairzee API listening on :${env.PORT} (${env.NODE_ENV})`));

  let closing = false;
  const shutdown = async (signal: string) => {
    if (closing) return;
    closing = true;
    logger.info({ signal }, 'shutting down');
    const force = setTimeout(() => process.exit(1), 10_000);
    force.unref();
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
