import type { NextFunction, Request, Response } from 'express';
import type { ZodTypeAny, z } from 'zod';
import { zodToAppError } from '../lib/errors';

type Source = 'body' | 'query' | 'params';

/** Parses `req[source]` with the schema and replaces it with the typed result. */
export const validate =
  <T extends ZodTypeAny>(schema: T, source: Source = 'body') =>
  (req: Request, _res: Response, next: NextFunction) => {
    const result = schema.safeParse(req[source]);
    if (!result.success) return next(zodToAppError(result.error));
    // Express 4 lets us reassign query/params/body.
    (req as unknown as Record<Source, unknown>)[source] = result.data;
    next();
  };

export type Parsed<T extends ZodTypeAny> = z.infer<T>;
