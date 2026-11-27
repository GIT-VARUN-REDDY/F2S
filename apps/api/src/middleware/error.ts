import type { NextFunction, Request, Response } from 'express';
import { ZodError } from 'zod';
import mongoose from 'mongoose';
import { logger } from '../config/logger';
import { AppError, zodToAppError } from '../lib/errors';

export function notFoundHandler(req: Request, res: Response) {
  res.status(404).json({ error: { code: 'NOT_FOUND', message: `No route for ${req.method} ${req.path}` } });
}

// eslint-disable-next-line @typescript-eslint/no-unused-vars
export function errorHandler(err: unknown, req: Request, res: Response, _next: NextFunction) {
  let app: AppError;

  if (err instanceof AppError) app = err;
  else if (err instanceof ZodError) app = zodToAppError(err);
  else if (err instanceof mongoose.Error.CastError) app = new AppError(400, 'BAD_ID', 'Invalid identifier');
  else if ((err as { code?: number }).code === 11000) app = new AppError(409, 'DUPLICATE', 'That already exists');
  else if ((err as { type?: string }).type === 'entity.too.large') app = new AppError(413, 'TOO_LARGE', 'Request is too large');
  else if ((err as { type?: string }).type === 'entity.parse.failed') app = new AppError(400, 'BAD_JSON', 'Malformed JSON');
  else {
    logger.error({ err, path: req.path, method: req.method, user: req.user?.id }, 'unhandled error');
    app = new AppError(500, 'INTERNAL', 'Something went wrong on our side');
  }

  res.status(app.status).json({ error: { code: app.code, message: app.message, details: app.details } });
}
