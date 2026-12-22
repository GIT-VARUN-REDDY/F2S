import { type Outcome, type PlayerIdx } from './types.js';

export const PONG = {
  W: 800,
  H: 500,
  PADDLE_H: 90,
  PADDLE_W: 12,
  PADDLE_X: 24,
  BALL_R: 9,
  PADDLE_SPEED: 440,
  BALL_SPEED0: 380,
  BALL_MAX: 900,
  SPEEDUP: 1.06,
  MAX_BOUNCE_DEG: 58,
  WIN_SCORE: 7,
  COUNTDOWN_MS: 1500,
  TICK_HZ: 30,
} as const;

export interface PongState extends Outcome {
  /** Paddle centre y for player 0 (left) and player 1 (right). */
  p: [number, number];
  /** Held direction per player: -1 up, 0 idle, 1 down. */
  dir: [-1 | 0 | 1, -1 | 0 | 1];
  ball: { x: number; y: number; vx: number; vy: number };
  score: [number, number];
  phase: 'countdown' | 'playing' | 'over';
  countdown: number;
  /** Player the next serve travels towards. */
  serve: PlayerIdx;
}

export function createPong(first: PlayerIdx = 0): PongState {
  return {
    p: [PONG.H / 2, PONG.H / 2],
    dir: [0, 0],
    ball: { x: PONG.W / 2, y: PONG.H / 2, vx: 0, vy: 0 },
    score: [0, 0],
    phase: 'countdown',
    countdown: PONG.COUNTDOWN_MS,
    serve: first,
    winner: null,
    draw: false,
  };
}

export function setPongDir(s: PongState, who: PlayerIdx, dir: number): void {
  s.dir[who] = dir < 0 ? -1 : dir > 0 ? 1 : 0;
}

function launch(s: PongState, rand: () => number) {
  const angle = ((rand() * 2 - 1) * 25 * Math.PI) / 180;
  const sign = s.serve === 0 ? -1 : 1;
  s.ball.x = PONG.W / 2;
  s.ball.y = PONG.H / 2;
  s.ball.vx = Math.cos(angle) * PONG.BALL_SPEED0 * sign;
  s.ball.vy = Math.sin(angle) * PONG.BALL_SPEED0;
}

function bounceOffPaddle(s: PongState, who: PlayerIdx, paddleY: number) {
  const half = PONG.PADDLE_H / 2;
  const offset = Math.max(-1, Math.min(1, (s.ball.y - paddleY) / half));
  const angle = (offset * PONG.MAX_BOUNCE_DEG * Math.PI) / 180;
  const speed = Math.min(PONG.BALL_MAX, Math.hypot(s.ball.vx, s.ball.vy) * PONG.SPEEDUP);
  const dirX = who === 0 ? 1 : -1;
  s.ball.vx = Math.cos(angle) * speed * dirX;
  s.ball.vy = Math.sin(angle) * speed;
  s.ball.x =
    who === 0
      ? PONG.PADDLE_X + PONG.PADDLE_W + PONG.BALL_R
      : PONG.W - PONG.PADDLE_X - PONG.PADDLE_W - PONG.BALL_R;
}

function pointScored(s: PongState, scorer: PlayerIdx) {
  s.score[scorer] += 1;
  s.ball.vx = 0;
  s.ball.vy = 0;
  s.ball.x = PONG.W / 2;
  s.ball.y = PONG.H / 2;
  if (s.score[scorer] >= PONG.WIN_SCORE) {
    s.phase = 'over';
    s.winner = scorer;
    return;
  }
  s.phase = 'countdown';
  s.countdown = PONG.COUNTDOWN_MS;
  s.serve = scorer === 0 ? 1 : 0; // serve towards the player who just conceded
}

/** Advances the simulation in place, with swept tests for fast paddle crossings. */
export function stepPong(s: PongState, dtMs: number, rand: () => number = Math.random): PongState {
  if (s.phase === 'over') return s;
  const dt = Math.min(dtMs, 50) / 1000;
  const half = PONG.PADDLE_H / 2;
  const previousP: [number, number] = [...s.p];

  for (const i of [0, 1] as const) {
    s.p[i] = Math.max(half, Math.min(PONG.H - half, s.p[i] + s.dir[i] * PONG.PADDLE_SPEED * dt));
  }

  if (s.phase === 'countdown') {
    s.countdown -= dtMs;
    if (s.countdown <= 0) {
      s.countdown = 0;
      s.phase = 'playing';
      launch(s, rand);
    }
    return s;
  }

  const b = s.ball;
  const nextX = b.x + b.vx * dt;

  if (b.vx !== 0 && dt > 0) {
    const who: PlayerIdx = b.vx < 0 ? 0 : 1;
    const inset = PONG.PADDLE_X + PONG.PADDLE_W + PONG.BALL_R;
    const contactX = who === 0 ? inset : PONG.W - inset;
    const crossed = who === 0 ? b.x >= contactX && nextX <= contactX : b.x <= contactX && nextX >= contactX;
    if (crossed) {
      // Test at the contact plane, not at the post-tick position. A fast ball
      // can pass the whole paddle in one tick. Reflect y if it hits a wall first.
      const contactTime = (contactX - b.x) / b.vx;
      const rawY = b.y + b.vy * contactTime;
      const minY = PONG.BALL_R;
      const maxY = PONG.H - minY;
      const impactY = rawY < minY ? 2 * minY - rawY : rawY > maxY ? 2 * maxY - rawY : rawY;
      const paddleY = Math.max(half, Math.min(PONG.H - half, previousP[who] + s.dir[who] * PONG.PADDLE_SPEED * contactTime));
      if (Math.abs(impactY - paddleY) <= half + PONG.BALL_R) {
        b.y = impactY;
        bounceOffPaddle(s, who, paddleY);
        return s;
      }
    }
  }

  b.x = nextX;
  b.y += b.vy * dt;

  if (b.y - PONG.BALL_R < 0) {
    b.y = PONG.BALL_R;
    b.vy = Math.abs(b.vy);
  } else if (b.y + PONG.BALL_R > PONG.H) {
    b.y = PONG.H - PONG.BALL_R;
    b.vy = -Math.abs(b.vy);
  }

  if (b.x + PONG.BALL_R < 0) {
    pointScored(s, 1);
  } else if (b.x - PONG.BALL_R > PONG.W) {
    pointScored(s, 0);
  }
  return s;
}
