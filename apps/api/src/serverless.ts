import type { IncomingMessage, ServerResponse } from 'node:http';
import mongoose from 'mongoose';
import { createApp } from './app';
import { env } from './config/env';

let connectPromise: Promise<typeof mongoose> | null = null;

function ensureDb() {
  if (mongoose.connection.readyState === 1) return Promise.resolve(mongoose);
  if (!connectPromise) {
    mongoose.set('strictQuery', true);
    connectPromise = mongoose
      .connect(env.MONGODB_URI, { maxPoolSize: 10, serverSelectionTimeoutMS: 10_000 })
      .catch((err) => {
        connectPromise = null;
        throw err;
      });
  }
  return connectPromise;
}

let appInstance: ReturnType<typeof createApp> | null = null;

export default async function handler(req: IncomingMessage, res: ServerResponse) {
  await ensureDb();
  appInstance ??= createApp();
  return appInstance(req as Parameters<typeof appInstance>[0], res as Parameters<typeof appInstance>[1]);
}
