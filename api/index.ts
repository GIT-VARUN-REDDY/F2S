import type { IncomingMessage, ServerResponse } from 'node:http';
import mongoose from 'mongoose';
import { createApp } from '../apps/api/src/app';
import { env } from '../apps/api/src/config/env';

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

const app = createApp();

export default async function handler(req: IncomingMessage, res: ServerResponse) {
  await ensureDb();
  return app(req as Parameters<typeof app>[0], res as Parameters<typeof app>[1]);
}
