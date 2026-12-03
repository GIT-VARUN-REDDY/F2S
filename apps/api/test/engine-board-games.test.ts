import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  PONG,
  applyCheckers,
  applyChess,
  checkersLegalMoves,
  createCheckers,
  createChess,
  createPong,
  setPongDir,
  stepPong,
  type CheckersState,
  type ChessMove,
  type MoveResult,
  type PlayerIdx,
} from '@f2s/shared';

function stateOf<T>(result: MoveResult<T>): T {
  if (!result.ok) assert.fail(result.error);
  return result.state;
}

function chessLine(line: ChessMove[]) {
  return line.reduce(
    (state, move, idx) => stateOf(applyChess(state, (idx % 2) as PlayerIdx, move)),
    createChess(),
  );
}

test('chess exposes legal targets and rotates turn after a legal move', () => {
  const opening = createChess();
  const e4 = { from: 'e2', to: 'e4' };
  assert.deepEqual(opening.legal.e2?.slice().sort(), ['e3', 'e4']);
  assert.deepEqual(applyChess(opening, 1, e4), { ok: false, error: 'Not your turn' });
  assert.deepEqual(applyChess(opening, 0, { from: 'e2', to: 'e5' }), { ok: false, error: 'Illegal move' });

  const moved = stateOf(applyChess(opening, 0, e4));
  assert.equal(moved.turn, 'b');
  assert.equal(moved.fen, 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1');
  assert.deepEqual(moved.lastMove, e4);
  assert.deepEqual(moved.moves, ['e4']);
  assert.equal(opening.moves.length, 0);
});

test('chess distinguishes checkmate and promotion in authoritative state', () => {
  const mate = chessLine([
    { from: 'f2', to: 'f3' },
    { from: 'e7', to: 'e5' },
    { from: 'g2', to: 'g4' },
    { from: 'd8', to: 'h4' },
  ]);
  assert.equal(mate.inCheck, true);
  assert.equal(mate.winner, 1);
  assert.equal(mate.reason, 'checkmate');
  assert.deepEqual(mate.legal, {});
  assert.deepEqual(applyChess(mate, 0, { from: 'e2', to: 'e4' }), { ok: false, error: 'Game is over' });

  const promoted = chessLine([
    { from: 'a2', to: 'a4' }, { from: 'h7', to: 'h5' },
    { from: 'a4', to: 'a5' }, { from: 'h5', to: 'h4' },
    { from: 'a5', to: 'a6' }, { from: 'h4', to: 'h3' },
    { from: 'a6', to: 'b7' }, { from: 'h3', to: 'g2' },
    { from: 'b7', to: 'a8', promotion: 'n' },
  ]);
  assert.equal(promoted.moves.at(-1), 'bxa8=N');
  assert.match(promoted.fen, /^Nnbqkbnr\//);
  assert.equal(promoted.turn, 'b');
});

test('chess detects repeated positions from the complete move history', () => {
  const cycle = [
    { from: 'g1', to: 'f3' }, { from: 'g8', to: 'f6' },
    { from: 'f3', to: 'g1' }, { from: 'f6', to: 'g8' },
  ];
  const repeated = chessLine([...cycle, ...cycle]);
  assert.equal(repeated.draw, true);
  assert.equal(repeated.winner, null);
  assert.equal(repeated.reason, 'repetition');
});

test('checkers opening move changes the board and grants the other player the turn', () => {
  const original = createCheckers();
  const move = { from: 40, to: 33 };
  assert.deepEqual(applyCheckers(original, 1, move), { ok: false, error: 'Not your turn' });
  assert.deepEqual(applyCheckers(original, 0, { from: 40, to: 24 }), { ok: false, error: 'Illegal move' });
  const result = stateOf(applyCheckers(original, 0, move));
  assert.equal(result.board[40], null);
  assert.deepEqual(result.board[33], { p: 0, k: false });
  assert.deepEqual(result.lastMove, [40, 33]);
  assert.equal(result.turn, 1);
  assert.deepEqual(original.board[40], { p: 0, k: false });
});

function checkerPosition(pieces: Array<[number, PlayerIdx, boolean?]>): CheckersState {
  const state = createCheckers();
  state.board.fill(null);
  for (const [index, player, king] of pieces) state.board[index] = { p: player, k: king ?? false };
  return state;
}

test('checkers forces captures and continuation by the same piece', () => {
  const original = checkerPosition([[40, 0], [42, 0], [35, 1], [21, 1], [8, 1]]);
  assert.deepEqual(checkersLegalMoves(original), [{ from: 42, to: 28 }]);
  assert.equal(applyCheckers(original, 0, { from: 40, to: 33 }).ok, false);
  const jumped = stateOf(applyCheckers(original, 0, { from: 42, to: 28 }));
  assert.equal(jumped.board[35], null);
  assert.equal(jumped.chainAt, 28);
  assert.equal(jumped.turn, 0);
  assert.deepEqual(applyCheckers(jumped, 0, { from: 40, to: 33 }), {
    ok: false, error: 'Must continue jumping with the active piece',
  });
  const continued = stateOf(applyCheckers(jumped, 0, { from: 28, to: 14 }));
  assert.equal(continued.board[21], null);
  assert.equal(continued.chainAt, null);
  assert.equal(continued.turn, 1);
  assert.deepEqual(continued.lastMove, [28, 14]);
});

test('checkers stops a capture chain when crowning, and can win by last capture', () => {
  const original = checkerPosition([[17, 0], [10, 1], [12, 1]]);
  const crowned = stateOf(applyCheckers(original, 0, { from: 17, to: 3 }));
  assert.deepEqual(crowned.board[3], { p: 0, k: true });
  assert.equal(crowned.chainAt, null);
  assert.equal(crowned.turn, 1);
  const last = checkerPosition([[17, 0], [10, 1]]);
  const won = stateOf(applyCheckers(last, 0, { from: 17, to: 3 }));
  assert.equal(won.winner, 0);
  assert.deepEqual(checkersLegalMoves(won), []);
});

test('Pong changes only the controlling player’s paddle and honors release and bounds', () => {
  const state = createPong();
  setPongDir(state, 0, -1);
  stepPong(state, 50, () => 0.5);
  assert.deepEqual(state.p, [228, 250]);
  assert.deepEqual([state.ball.x, state.ball.y], [400, 250]);
  setPongDir(state, 0, 0);
  stepPong(state, 50, () => 0.5);
  assert.deepEqual(state.p, [228, 250]);
  setPongDir(state, 1, 1);
  for (let i = 0; i < 10; i++) stepPong(state, 50, () => 0.5);
  assert.equal(state.p[1], PONG.H - PONG.PADDLE_H / 2);
});

test('Pong serves after the countdown, scores for the opposite side, and stops at seven', () => {
  const state = createPong(1);
  stepPong(state, PONG.COUNTDOWN_MS, () => 0.5);
  assert.equal(state.phase, 'playing');
  assert.equal(state.ball.vx, PONG.BALL_SPEED0);

  state.ball = { x: -PONG.BALL_R - 1, y: 30, vx: -PONG.BALL_SPEED0, vy: 0 };
  stepPong(state, 10, () => 0.5);
  assert.deepEqual(state.score, [0, 1]);
  assert.equal(state.phase, 'countdown');
  assert.equal(state.serve, 0);
  assert.deepEqual([state.ball.x, state.ball.y], [400, 250]);

  state.score[1] = PONG.WIN_SCORE - 1;
  state.phase = 'playing';
  state.ball = { x: -PONG.BALL_R - 1, y: 30, vx: -PONG.BALL_SPEED0, vy: 0 };
  stepPong(state, 10, () => 0.5);
  assert.deepEqual(state.score, [0, PONG.WIN_SCORE]);
  assert.equal(state.phase, 'over');
  assert.equal(state.winner, 1);
});

test('Pong detects swept collisions at maximum speed on both paddle faces', () => {
  for (const direction of [-1, 1]) {
    const state = createPong();
    state.phase = 'playing';
    state.ball = {
      x: direction === -1 ? 47 : PONG.W - 47,
      y: PONG.H / 2,
      vx: direction * PONG.BALL_MAX,
      vy: 0,
    };
    stepPong(state, 50, () => 0.5);
    assert.ok(state.ball.vx * direction < 0, 'the paddle should reflect the crossing');
    assert.deepEqual(state.score, [0, 0]);
  }
});

test('Pong does not reflect a fast crossing outside the paddle or after passing it', () => {
  const state = createPong();
  state.phase = 'playing';
  state.ball = { x: 47, y: 170, vx: -PONG.BALL_MAX, vy: 0 };
  stepPong(state, 50, () => 0.5);
  assert.equal(state.ball.vx, -PONG.BALL_MAX);

  // The paddle must not reach behind its collision face to recover a miss.
  state.ball.y = PONG.H / 2;
  stepPong(state, 50, () => 0.5);
  assert.deepEqual(state.score, [0, 1]);
});

test('Pong finds the impact point after a preceding wall reflection', () => {
  const state = createPong();
  state.phase = 'playing';
  state.p[0] = PONG.PADDLE_H / 2;
  // Before reaching the left paddle, the ball strikes the upper wall.
  state.ball = { x: 75, y: 14, vx: -600, vy: -450 };
  stepPong(state, 50, () => 0.5);
  assert.ok(state.ball.vx > 0);
  assert.equal(state.ball.y, 26.5);
});
