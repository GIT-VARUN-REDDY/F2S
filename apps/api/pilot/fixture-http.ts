import { createHash, timingSafeEqual } from 'node:crypto';
import { createServer, type IncomingMessage, type ServerResponse } from 'node:http';
import { createChallengeStore, maxSelfieJpeg, splitCaptures } from '../src/lib/live-selfie-challenges';

const h = (bytes: string | Uint8Array) => createHash('sha256').update(bytes).digest();
const bodyLimit = 8 + 3 * maxSelfieJpeg;
class RequestError extends Error {
  constructor(readonly status: number) { super('Invalid fixture request'); }
}
async function read(req: IncomingMessage, max: number) {
  if (req.headers['content-encoding'] || !/^\d+$/.test(req.headers['content-length'] ?? '')) {
    req.resume();
    throw new RequestError(400);
  }
  const size = Number(req.headers['content-length']);
  if (size < 1 || size > max) {
    req.resume();
    throw new RequestError(413);
  }
  const bytes = Buffer.alloc(size);
  try {
    let offset = 0;
    for await (const chunk of req) {
      const b = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
      if (offset + b.length > size) { b.fill(0); throw new RequestError(413); }
      b.copy(bytes, offset);
      offset += b.length;
      b.fill(0);
    }
    if (offset !== size) throw new RequestError(400);
    return bytes;
  } catch (e) { bytes.fill(0); throw e; }
}

export function newFixture(opts: {
  token: string;
  expires: number;
  compare: (profile: Buffer, front: Buffer, turn: Buffer, direction: -1 | 1) => Promise<'match' | 'mismatch' | 'capture'>;
  validateProfile: (photo: Buffer) => Promise<boolean>;
  clock?: () => number;
}) {
  const clock = opts.clock ?? Date.now;
  if (!/^[A-Za-z0-9_-]{43,64}$/.test(opts.token) || !Number.isSafeInteger(opts.expires) ||
      opts.expires <= clock() || opts.expires > clock() + 72 * 60 * 60_000) throw Error('Missing or invalid pilot access');
  const key = h('Bearer ' + opts.token);
  const challenges = createChallengeStore(clock);
  let baseline: {digest: string; expires: number} | undefined;
  let stamps: number[] = [], active = false, reading = false;
  type Outcome = { id: string; state: 'pending' | 'verified' | 'rejected' | 'retry'; deadline: number; message?: string };
  let result: Outcome | undefined;
  function visible() {
    if (!result) return { state: 'none' };
    if (result.state === 'pending' && result.deadline <= clock()) {
      return { ...result, state: 'retry', message: 'No result came back. This isn’t a rejection.' };
    }
    return result;
  }
  async function finish(job: Outcome, packet: Buffer, photo: Buffer, frames: readonly [Buffer, Buffer], direction: -1 | 1) {
    try {
      const verdict = await opts.compare(photo, frames[0], frames[1], direction);
      if (result === job && clock() < job.deadline) {
        job.state = verdict === 'match' ? 'verified' : verdict === 'mismatch' ? 'rejected' : 'retry';
        if (job.state === 'rejected') job.message = 'The selfie didn’t match the selected photo.';
        if (job.state === 'retry') job.message = 'Couldn’t confirm the live capture. Follow the arrow slowly in steady light.';
      }
    } catch {
      if (result === job && clock() < job.deadline) {
        job.state = 'retry';
        job.message = 'No result came back. This isn’t a rejection.';
      }
    } finally {
      packet.fill(0);
      active = false;
    }
  }
  function json(res: ServerResponse, status: number, value: object) {
    res.writeHead(status, {'Content-Type': 'application/json', 'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff', 'X-Robots-Tag': 'noindex'});
    res.end(JSON.stringify(value));
  }
  const server = createServer(async (req, res) => {
    if (req.method === 'GET' && req.url === '/healthz') return json(res, 200, {ok: true});
    const accessible = clock() < opts.expires && timingSafeEqual(h(req.headers.authorization ?? ''), key);
    if (accessible && req.method === 'GET' && req.url === '/status') return json(res, 200, visible());
    if (!accessible || req.method !== 'POST' || (req.url !== '/profile-check' && req.url !== '/challenge' &&
        req.url !== '/submit' && req.url !== '/return-submit')) {
      req.resume();
      return json(res, 404, {error: 'Not found'});
    }
    if (req.url === '/profile-check' && req.headers['x-photo-consent'] !== 'fixture-profile-v2') {
      req.resume(); return json(res, 400, {error: 'Consent required'});
    }
    const type = req.url === '/challenge' ? 'application/json' : 'application/octet-stream';
    if (req.headers['content-type'] !== type) { req.resume(); return json(res, 415, {error: 'Unexpected input'}); }
    if (reading || active) { req.resume(); return json(res, 429, {error: 'Try again shortly'}); }
    const now = clock();
    stamps = stamps.filter(t => t > now - 10 * 60_000);
    if (stamps.length >= 14) { req.resume(); return json(res, 429, {error: 'Try again later'}); }
    stamps.push(now);
    let bytes: Buffer | undefined;
    reading = true;
    let handedOff = false;
    try {
      bytes = await read(req, req.url === '/challenge' ? 512 : req.url === '/profile-check' ? maxSelfieJpeg : bodyLimit);
      if (clock() >= opts.expires) throw new RequestError(404);
      if (req.url === '/profile-check') {
        baseline = undefined;
        result = undefined;
        if (bytes.length < 4 || bytes[0] !== 255 || bytes[1] !== 216 || bytes.at(-2) !== 255 || bytes.at(-1) !== 217) {
          return json(res, 400, {code:'PROFILE_DECODE_FAILED'});
        }
        if (!(await opts.validateProfile(bytes))) return json(res, 422, {code:'PROFILE_FACE_REQUIRED'});
        if (clock() >= opts.expires) throw new RequestError(404);
        baseline = {digest:h(bytes).toString('hex'), expires:Math.min(clock()+8*60_000,opts.expires)};
        return json(res, 200, {ready:true});
      }
      if (req.url === '/challenge') {
        let payload;
        try { payload = JSON.parse(bytes.toString('utf8')); } catch { throw new RequestError(400); }
        if (payload?.consent !== 'fixture-selfie-v1' || !/^[a-f0-9]{64}$/.test(payload?.frontDigest ?? '') ||
            !/^[a-f0-9]{64}$/.test(payload?.profileDigest ?? '')) throw new RequestError(400);
        if (!baseline || baseline.expires <= clock() || baseline.digest !== payload.profileDigest) {
          return json(res, 409, {code:'PROFILE_CHECK_NEEDED'});
        }
        const c = challenges.issue('fixture', payload.profileDigest, payload.frontDigest);
        if (!c) throw new RequestError(503);
        return json(res, 200, {challenge:c.id, direction:c.direction, expiresAt:Math.min(c.expires, opts.expires)});
      }
      const id = req.headers['x-selfie-challenge'];
      if (typeof id !== 'string' || !/^[\w-]{24}$/.test(id) || bytes.length < 16) throw new RequestError(400);
      const n = bytes.readUInt32BE();
      if (n < 4 || n > maxSelfieJpeg || n + 4 >= bytes.length) throw new RequestError(400);
      const photo = bytes.subarray(4,4+n);
      const digest = h(photo).toString('hex');
      const c = challenges.consume('fixture', id, digest);
      if (!baseline || baseline.expires <= clock() || baseline.digest !== digest) {
        return json(res, 409, {code:'PROFILE_CHECK_NEEDED'});
      }
      const frames = splitCaptures(bytes.subarray(4+n));
      if (!c || !frames || photo[0] !== 255 || photo[1] !== 216 || photo.at(-2) !== 255 || photo.at(-1) !== 217 ||
          photo.equals(frames[0]) || photo.equals(frames[1]) || h(frames[0]).toString('hex') !== c.digest) throw new RequestError(400);
      active = true;
      if (req.url === '/return-submit') {
        const job: Outcome = {id, state: 'pending', deadline: Math.min(clock()+10*60_000, opts.expires)};
        result = job;
        handedOff = true;
        void finish(job, bytes, photo, frames, c.direction);
        return json(res, 202, job);
      }
      const verdict = await opts.compare(photo,frames[0],frames[1],c.direction);
      if (clock() >= opts.expires) throw new RequestError(404);
      return json(res, 200, {verdict});
    } catch (err) {
      return json(res, err instanceof RequestError ? err.status : 503, {error:'Check unavailable or expired. Start again.'});
    } finally {
      reading = false;
      if (!handedOff) {
        bytes?.fill(0);
        active = false;
      }
    }
  });
  server.requestTimeout = 15_000;
  server.headersTimeout = 10_000;
  return server;
}
