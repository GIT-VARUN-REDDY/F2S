import assert from 'node:assert/strict';
import test from 'node:test';
import {
  applyConnect4,
  applyReversi,
  applyTicTacToe,
  createConnect4,
  createReversi,
  createTicTacToe,
  reversiLegalMoves,
  type MoveResult,
  type PlayerIdx,
} from '@f2s/shared';

function accepted<S>(result: MoveResult<S>): S {
  if (!result.ok) assert.fail(result.error);
  return result.state;
}

const player = (index: number): PlayerIdx => index % 2 === 0 ? 0 : 1;

test('Tic-Tac-Toe: marks, alternate turns, occupied cells, and a winning line', () => {
  const opening = createTicTacToe();
  assert.deepEqual(opening.board, Array(9).fill(0));
  assert.deepEqual(applyTicTacToe(opening, 1, { cell: 0 }), { ok: false, error: 'Not your turn' });
  assert.deepEqual(applyTicTacToe(opening, 0, { cell: 9 }), { ok: false, error: 'Invalid cell' });

  const first = accepted(applyTicTacToe(opening, 0, { cell: 4 }));
  assert.equal(first.board[4], 1);
  assert.equal(opening.board[4], 0);
  assert.equal(first.turn, 1);
  assert.deepEqual(applyTicTacToe(first, 1, { cell: 4 }), { ok: false, error: 'Cell taken' });

  const won = [0, 3, 1, 5].reduce((state, cell, i) =>
    accepted(applyTicTacToe(state, player(i + 1), { cell })), first);
  assert.equal(won.board[0], 2);
  assert.equal(won.lastMove, 5);
  assert.equal(won.winner, 0);
  assert.deepEqual(won.winLine, [3, 4, 5]);
  assert.deepEqual(applyTicTacToe(won, 1, { cell: 6 }), { ok: false, error: 'Game is over' });
});

test('Tic-Tac-Toe: a full board without a winning line is a draw', () => {
  const drawn = [0, 1, 2, 4, 3, 5, 7, 6, 8].reduce((state, cell, i) =>
    accepted(applyTicTacToe(state, player(i), { cell })), createTicTacToe());
  assert.equal(drawn.draw, true);
  assert.equal(drawn.winner, null);
  assert.equal(drawn.winLine, null);
});

test('Connect 4: discs fall bottom-first, alternate marks, and reject a full column', () => {
  const opening = createConnect4();
  assert.deepEqual(opening.board, Array(42).fill(0));
  assert.deepEqual(applyConnect4(opening, 1, { col: 3 }), { ok: false, error: 'Not your turn' });
  assert.deepEqual(applyConnect4(opening, 0, { col: 7 }), { ok: false, error: 'Invalid column' });
  let state = opening;
  for (let i = 0; i < 6; i++) {
    state = accepted(applyConnect4(state, player(i), { col: 3 }));
    const cell = (5 - i) * 7 + 3;
    assert.equal(state.lastMove, cell);
    assert.equal(state.board[cell], player(i) + 1);
    assert.equal(state.turn, player(i + 1));
  }
  assert.deepEqual(applyConnect4(state, 0, { col: 3 }), { ok: false, error: 'Column is full' });
  assert.equal(opening.board[38], 0);
});

test('Connect 4: horizontal, vertical and both diagonal wins stop play', () => {
  const cases: { moves: number[]; line: number[] }[] = [
    { moves: [0, 0, 1, 1, 2, 2, 3], line: [35, 36, 37, 38] },
    { moves: [0, 1, 0, 1, 0, 1, 0], line: [14, 21, 28, 35] },
    { moves: [0, 1, 1, 2, 4, 2, 2, 3, 4, 3, 5, 3, 3], line: [17, 23, 29, 35] },
    { moves: [6, 5, 5, 4, 2, 4, 4, 3, 2, 3, 1, 3, 3], line: [17, 25, 33, 41] },
  ];
  for (const { moves, line } of cases) {
    const won = moves.reduce((state, col, i) =>
      accepted(applyConnect4(state, player(i), { col })), createConnect4());
    assert.equal(won.winner, 0);
    assert.deepEqual(won.winLine, line);
    assert.deepEqual(applyConnect4(won, 1, { col: 6 }), { ok: false, error: 'Game is over' });
  }
});

test('Reversi: only flanking squares are legal, and a move flips the captured discs', () => {
  const opening = createReversi();
  assert.deepEqual(reversiLegalMoves(opening.board, 0), [19, 26, 37, 44]);
  assert.deepEqual(applyReversi(opening, 1, { cell: 18 }), { ok: false, error: 'Not your turn' });
  assert.deepEqual(applyReversi(opening, 0, { cell: 0 }), { ok: false, error: 'Move must flip at least one disc' });
  assert.deepEqual(applyReversi(opening, 0, { cell: 27 }), { ok: false, error: 'Square is occupied' });
  const first = accepted(applyReversi(opening, 0, { cell: 19 }));
  assert.equal(first.board[19], 0);
  assert.equal(first.board[27], 0);
  assert.equal(opening.board[27], 1);
  assert.deepEqual(first.counts, [4, 1]);
  assert.deepEqual(reversiLegalMoves(first.board, first.turn), [18, 20, 34]);
  const second = accepted(applyReversi(first, 1, { cell: 18 }));
  assert.equal(second.turn, 0);
  assert.deepEqual(second.counts, [3, 3]);
});

test('Reversi: forced pass preserves the mover, and no legal moves decides the winner', () => {
  // Almost-full fixture with two independently flanked discs on the top row.
  const board = createReversi().board.map((): 0 | 1 | null => 0);
  board[1] = 1;
  board[2] = null;
  board[4] = 1;
  board[5] = null;
  const opening = { ...createReversi(), board, counts: [60, 2] as [number, number] };
  const pass = accepted(applyReversi(opening, 0, { cell: 2 }));
  assert.equal(pass.passedLast, true);
  assert.equal(pass.turn, 0);
  assert.deepEqual(reversiLegalMoves(pass.board, 1), []);
  const won = accepted(applyReversi(pass, 0, { cell: 5 }));
  assert.equal(won.winner, 0);
  assert.deepEqual(won.counts, [64, 0]);
  assert.deepEqual(applyReversi(won, 0, { cell: 6 }), { ok: false, error: 'Game is over' });
});
