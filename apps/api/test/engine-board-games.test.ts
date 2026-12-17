import assert from 'node:assert/strict';
import { test } from 'node:test';
import {
  applyCheckers,
  applyChess,
  checkersLegalMoves,
  createCheckers,
  createChess,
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
