import compression from 'compression';
import cookieParser from 'cookie-parser';
import cors from 'cors';
import express, { type NextFunction, type Request, type Response } from 'express';
import helmet from 'helmet';
import mongoose from 'mongoose';
import { pinoHttp } from 'pino-http';
import { env } from './config/env';
import { logger } from './config/logger';
import { forbidden } from './lib/errors';
import { errorHandler, notFoundHandler } from './middleware/error';
import { apiLimiter } from './middleware/rateLimit';
import { adminRouter } from './routes/admin';
import { authRouter } from './routes/auth';
import { browserRouter } from './routes/browser';
import { callsRouter } from './routes/calls';
import { chatRouter } from './routes/chat';
import { discoverRouter } from './routes/discover';
import { growthRouter } from './routes/growth';
import { notificationsRouter } from './routes/notifications';
import { pairsRouter } from './routes/pairs';
import { profileRouter } from './routes/profile';
import { pushRouter } from './routes/push';
import { safetyRouter } from './routes/safety';
import { uploadsRouter } from './routes/uploads';

const SAFE_METHODS = new Set(['GET', 'HEAD', 'OPTIONS']);

/**
 * Cookie auth + cross-site hosting (SPA and API on different domains) makes CSRF a real concern.
 * Browsers always send `Origin` on cross-site writes, so a write from an origin we don't know is refused.
 */
function originGuard(req: Request, _res: Response, next: NextFunction) {
  if (SAFE_METHODS.has(req.method)) return next();
  const origin = req.get('origin')?.replace(/\/$/, '');
  if (!origin) return next();
  const host = (req.get('x-forwarded-host') ?? req.get('host') ?? '').split(',')[0].trim();
  const sameHost = host ? origin === `https://${host}` || origin === `http://${host}` : false;
  if (!sameHost && !env.clientOrigins.includes(origin)) {
    return next(forbidden('Request origin is not allowed', 'BAD_ORIGIN'));
  }
  next();
}

export function createApp() {
  const app = express();
  app.set('trust proxy', env.TRUST_PROXY);
  app.disable('x-powered-by');

  app.use(
    pinoHttp({
      logger,
      autoLogging: { ignore: (req) => req.url === '/api/health' },
      customLogLevel: (_req, res, err) => (err || res.statusCode >= 500 ? 'error' : res.statusCode >= 400 ? 'warn' : 'info'),
      serializers: {
        req: (req: { id: unknown; method: string; url: string }) => ({ id: req.id, method: req.method, url: req.url }),
        res: (res: { statusCode: number }) => ({ statusCode: res.statusCode }),
      },
    }),
  );
  app.use(helmet({ crossOriginResourcePolicy: { policy: 'cross-origin' } }));
  app.use(
    cors({
      origin: (origin, cb) => cb(null, !origin || env.clientOrigins.includes(origin)),
      credentials: true,
      methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'],
      maxAge: 600,
    }),
  );
  app.use(compression());
  app.use(express.json({ limit: '100kb' }));
  app.use(cookieParser());

  app.get('/api/health', (_req, res) => {
    const dbUp = mongoose.connection.readyState === 1;
    res.status(dbUp ? 200 : 503).json({ ok: dbUp, uptime: Math.round(process.uptime()) });
  });

  app.use('/api', apiLimiter, originGuard);
  if (env.PAIRZEE_QA_FIREBASE_PROJECT) {
    app.use('/api/auth', (req, res, next) => {
      // The Android client reloads its session and socket token after login.
      // Both GET routes still go through authRouter's requireAuth middleware.
      const sessionWrite = req.method === 'POST' && ['/login', '/refresh', '/logout'].includes(req.path);
      const sessionRead = req.method === 'GET' && ['/me', '/socket-token'].includes(req.path);
      if (sessionWrite || sessionRead) return next();
      res.status(403).json({ error: 'Only the two test accounts can use QA.' });
    });
    app.use(['/api/uploads', '/api/browser', '/api/admin'], (_req, res) => {
      res.status(404).json({ error: 'Unavailable in the test environment.' });
    });
  }
  app.use('/api/auth', authRouter);
  app.use('/api/profile', profileRouter);
  app.use('/api/uploads', uploadsRouter);
  app.use('/api/discover', discoverRouter);
  app.use('/api/growth', growthRouter);
  app.use('/api/pairs', pairsRouter);
  app.use('/api/notifications', notificationsRouter);
  app.use('/api/chat', chatRouter);
  app.use('/api/safety', safetyRouter);
  app.use('/api/push', pushRouter);
  app.use('/api/calls', callsRouter);
  app.use('/api/browser', browserRouter);
  app.use('/api/admin', adminRouter);

  app.use(notFoundHandler);
  app.use(errorHandler);
  return app;
}
