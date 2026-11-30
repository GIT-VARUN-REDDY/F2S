import jwt from 'jsonwebtoken';
import { env } from '../config/env';
import { AppError, unauthorized } from './errors';

type Typ = 'access' | 'socket';

interface Claims {
  sub: string;
  typ: Typ;
}

export function signAccessToken(userId: string): string {
  return jwt.sign({ typ: 'access' satisfies Typ }, env.JWT_ACCESS_SECRET, {
    subject: userId,
    expiresIn: `${env.ACCESS_TTL_MIN}m`,
    algorithm: 'HS256',
  });
}

/** Short-lived token used only for the Socket.IO handshake. */
export function signSocketToken(userId: string): string {
  return jwt.sign({ typ: 'socket' satisfies Typ }, env.JWT_ACCESS_SECRET, {
    subject: userId,
    expiresIn: '90s',
    algorithm: 'HS256',
  });
}

function verify(token: string, typ: Typ): Claims {
  try {
    const payload = jwt.verify(token, env.JWT_ACCESS_SECRET, { algorithms: ['HS256'] }) as jwt.JwtPayload;
    if (payload.typ !== typ || typeof payload.sub !== 'string') throw unauthorized('Invalid token', 'INVALID_TOKEN');
    return { sub: payload.sub, typ };
  } catch (err) {
    if (err instanceof AppError) throw err;
    if (err instanceof jwt.TokenExpiredError) throw unauthorized('Session expired', 'TOKEN_EXPIRED');
    throw unauthorized('Invalid token', 'INVALID_TOKEN');
  }
}

export const verifyAccessToken = (token: string) => verify(token, 'access');
export const verifySocketToken = (token: string) => verify(token, 'socket');

export interface WorkerClaims {
  pid: string;
  members: [string, string];
  names: Record<string, string>;
}

/** Signed with a secret shared only with the browser worker. */
export function signWorkerToken(userId: string, claims: WorkerClaims): string {
  return jwt.sign(claims, env.WORKER_SHARED_SECRET, {
    subject: userId,
    expiresIn: '10m',
    algorithm: 'HS256',
    audience: 'pairzee-browser-worker',
  });
}
