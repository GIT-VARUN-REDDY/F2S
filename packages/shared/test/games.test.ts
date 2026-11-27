import { test } from 'node:test';
import assert from 'node:assert/strict';
import { applyTicTacToe, createTicTacToe, type TicTacToeState } from '../src/games/tictactoe';
import { applyConnect4, createConnect4, type Connect4State } from '../src/games/connect4';
import { PONG, createPong, setPongDir, stepPong } from '../src/games/pong';

function play<S>(
  apply: (s: S, who: 0 | 1, m: any) => { ok: true; state: S } | { ok: false; error: string },
  start: S,
  moves: Array<[0 | 1, unknown]>,
): S {
  let s = start;
  for (const [who, m] of moves) {
    const r = apply(s, who, m);
    assert.ok(r.ok, `move ${JSON.stringify(m)} by ${who} failed: ${!r.ok && r.error}`);
    s = r.state;
  }
  return s;
}

test('tictactoe: row win ends the game for the right player', () => {
  const s = play<TicTacToeState>(applyTicTacToe, createTicTacToe(0), [
    [0, { cell: 0 }],
    [1, { cell: 3 }],
    [0, { cell: 1 }],
    [1, { cell: 4 }],
    [0, { cell: 2 }],
  ]);
  assert.equal(s.winner, 0);
  assert.deepEqual(s.winLine, [0, 1, 2]);
  assert.equal(applyTicTacToe(s, 1, { cell: 8 }).ok, false);
});

test('tictactoe: draw detected, illegal moves rejected', () => {
  const s = play<TicTacToeState>(applyTicTacToe, createTicTacToe(0), [
    [0, { cell: 0 }], [1, { cell: 1 }], [0, { cell: 2 }],
    [1, { cell: 4 }], [0, { cell: 3 }], [1, { cell: 5 }],
    [0, { cell: 7 }], [1, { cell: 6 }], [0, { cell: 8 }],
  ]);
  assert.equal(s.draw, true);
  assert.equal(s.winner, null);

  const fresh = createTicTacToe(0);
  assert.equal(applyTicTacToe(fresh, 1, { cell: 0 }).ok, false, 'wrong turn');
  assert.equal(applyTicTacToe(fresh, 0, { cell: 9 }).ok, false, 'out of range');
  assert.equal(applyTicTacToe(fresh, 0, { cell: 1.5 }).ok, false, 'non-integer');
  const taken = applyTicTacToe(fresh, 0, { cell: 4 });
  assert.ok(taken.ok);
  assert.equal(applyTicTacToe(taken.state, 1, { cell: 4 }).ok, false, 'cell taken');
});

test('tictactoe: apply does not mutate the previous state', () => {
  const s0 = createTicTacToe(0);
  const snapshot = JSON.stringify(s0);
  applyTicTacToe(s0, 0, { cell: 0 });
  assert.equal(JSON.stringify(s0), snapshot);
});

test('connect4: pieces fall to the bottom and stack', () => {
  const s = play<Connect4State>(applyConnect4, createConnect4(0), [
    [0, { col: 3 }],
    [1, { col: 3 }],
  ]);
  assert.equal(s.board[5 * 7 + 3], 1);
  assert.equal(s.board[4 * 7 + 3], 2);
});

test('connect4: horizontal, vertical and diagonal wins', () => {
  const h = play<Connect4State>(applyConnect4, createConnect4(0), [
    [0, { col: 0 }], [1, { col: 0 }],
    [0, { col: 1 }], [1, { col: 1 }],
    [0, { col: 2 }], [1, { col: 2 }],
    [0, { col: 3 }],
  ]);
  assert.equal(h.winner, 0);
  assert.equal(h.winLine?.length, 4);

  const v = play<Connect4State>(applyConnect4, createConnect4(0), [
    [0, { col: 0 }], [1, { col: 1 }],
    [0, { col: 0 }], [1, { col: 1 }],
    [0, { col: 0 }], [1, { col: 1 }],
    [0, { col: 0 }],
  ]);
  assert.equal(v.winner, 0);

  // Rising diagonal for player 0 on (5,0),(4,1),(3,2),(2,3)
  const d = play<Connect4State>(applyConnect4, createConnect4(0), [
    [0, { col: 0 }], // p0 (5,0)
    [1, { col: 1 }], // p1 (5,1)
    [0, { col: 1 }], // p0 (4,1)
    [1, { col: 2 }], // p1 (5,2)
    [0, { col: 3 }], // p0 (5,3)
    [1, { col: 2 }], // p1 (4,2)
    [0, { col: 2 }], // p0 (3,2)
    [1, { col: 3 }], // p1 (4,3)
    [0, { col: 6 }], // filler
    [1, { col: 3 }], // p1 (3,3)
    [0, { col: 3 }], // p0 (2,3)  → diagonal complete
  ]);
  assert.equal(d.winner, 0);
  assert.deepEqual(d.winLine, [2 * 7 + 3, 3 * 7 + 2, 4 * 7 + 1, 5 * 7 + 0].sort((a, b) => a - b));
});

test('connect4: full column and invalid column are rejected', () => {
  let s = createConnect4(0);
  for (let i = 0; i < 6; i++) {
    const who = (i % 2) as 0 | 1;
    const r = applyConnect4(s, who, { col: 6 });
    assert.ok(r.ok);
    s = r.state;
  }
  assert.equal(applyConnect4(s, s.turn, { col: 6 }).ok, false);
  assert.equal(applyConnect4(s, s.turn, { col: 7 }).ok, false);
  assert.equal(applyConnect4(s, s.turn, { col: -1 }).ok, false);
});

test('pong: countdown, serve toward the right side, paddles clamp', () => {
  const s = createPong(1);
  assert.equal(s.phase, 'countdown');
  stepPong(s, PONG.COUNTDOWN_MS + 1, () => 0.5);
  assert.equal(s.phase, 'playing');
  assert.ok(s.ball.vx > 0, 'serve 1 travels toward player 1 (right)');
  assert.ok(Math.abs(s.ball.vy) < 1e-9, 'rand 0.5 => flat serve');

  setPongDir(s, 0, -1);
  for (let i = 0; i < 100; i++) stepPong(s, 33, () => 0.5);
  assert.equal(s.p[0], PONG.PADDLE_H / 2);
});

test('pong: ball bounces off a paddle and speeds up', () => {
  const s = createPong(0);
  stepPong(s, PONG.COUNTDOWN_MS + 1, () => 0.5); // serve toward player 0 (left), flat
  const v0 = Math.abs(s.ball.vx);
  let guard = 0;
  while (s.ball.vx < 0 && guard++ < 500) stepPong(s, 16, () => 0.5);
  assert.ok(s.ball.vx > 0, 'reflected rightwards');
  assert.ok(Math.abs(s.ball.vx) > v0, 'ball sped up');
  assert.equal(s.score[0] + s.score[1], 0, 'nobody scored');
});

test('pong: a missed ball scores and play eventually ends at WIN_SCORE', () => {
  const s = createPong(0);
  setPongDir(s, 1, -1); // player 1 hides in the corner and never defends
  let guard = 0;
  while (s.phase !== 'over' && guard++ < 200000) stepPong(s, 16, () => 0.5);
  assert.equal(s.phase, 'over');
  assert.equal(s.winner, 0);
  assert.equal(s.score[0], PONG.WIN_SCORE);
  assert.ok(s.score[1] < PONG.WIN_SCORE);
});

test('pong: huge dt is clamped so the ball cannot tunnel through a paddle', () => {
  const s = createPong(0);
  stepPong(s, PONG.COUNTDOWN_MS + 1, () => 0.5);
  s.ball.x = 100;
  s.ball.vx = -PONG.BALL_MAX;
  s.ball.vy = 0;
  stepPong(s, 5000, () => 0.5);
  assert.ok(s.ball.x > 0, 'ball still on the table after a 5s hiccup');
});
