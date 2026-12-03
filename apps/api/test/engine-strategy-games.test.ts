import assert from 'node:assert/strict';
import test from 'node:test';
import {
  applyBattleship,
  applyDots,
  applyMancala,
  createBattleship,
  createDots,
  createMancala,
  redactBattleship,
} from '@f2s/shared';

function applied<S>(result: { ok: true; state: S } | { ok: false; error: string }): S {
  assert.ok(result.ok, !result.ok ? result.error : undefined);
  return result.state;
}

test('Dots & Boxes draws each edge once, awards a box and keeps the scoring turn', () => {
  const opening = createDots();
  assert.equal(applyDots(opening, 1, { kind: 'h', idx: 0 }).ok, false);
  assert.equal(applyDots(opening, 0, { kind: 'v', idx: 20 }).ok, false);

  let board = applied(applyDots(opening, 0, { kind: 'h', idx: 0 }));
  assert.equal(opening.h[0], false);
  assert.equal(board.h[0], true);
  assert.equal(board.turn, 1);
  assert.equal(applyDots(board, 1, { kind: 'h', idx: 0 }).ok, false);
  board = applied(applyDots(board, 1, { kind: 'h', idx: 4 }));
  board = applied(applyDots(board, 0, { kind: 'v', idx: 0 }));
  board = applied(applyDots(board, 1, { kind: 'v', idx: 1 }));

  assert.deepEqual(board.lastEdge, { kind: 'v', idx: 1 });
  assert.equal(board.boxes[0], 1);
  assert.deepEqual(board.scores, [0, 1]);
  assert.equal(board.turn, 1);
});

test('Dots & Boxes awards both adjacent boxes when a single edge closes both', () => {
  const board = createDots();
  for (const i of [0, 1, 4, 5]) board.h[i] = true;
  for (const i of [0, 2]) board.v[i] = true;

  const scored = applied(applyDots(board, 0, { kind: 'v', idx: 1 }));

  assert.deepEqual(scored.boxes.slice(0, 2), [0, 0]);
  assert.deepEqual(scored.scores, [2, 0]);
  assert.equal(scored.turn, 0);
});

test('Mancala sows clockwise, awards a store landing, and rejects invalid picks', () => {
  const opening = createMancala();
  assert.equal(applyMancala(opening, 0, { pit: 6 }).ok, false);
  assert.equal(applyMancala(opening, 0, { pit: 7 }).ok, false);

  const board = applied(applyMancala(opening, 0, { pit: 2 }));

  assert.deepEqual(board.pits, [4, 4, 0, 5, 5, 5, 1, 4, 4, 4, 4, 4, 4, 0]);
  assert.equal(board.turn, 0);
  assert.equal(board.lastPit, 2);
  assert.equal(board.lastEvent, 'extra');
  assert.equal(opening.pits[2], 4);
  assert.equal(applyMancala(board, 0, { pit: 2 }).ok, false);
  assert.equal(applyMancala(board, 1, { pit: 7 }).ok, false);
});

test('Mancala captures opposite stones, and sweeps the remaining row on game end', () => {
  const captureSetup = createMancala();
  captureSetup.pits = [1, 0, 4, 4, 4, 4, 7, 4, 4, 4, 4, 4, 4, 0];
  const captured = applied(applyMancala(captureSetup, 0, { pit: 0 }));

  assert.equal(captured.lastEvent, 'capture');
  assert.equal(captured.pits[1], 0);
  assert.equal(captured.pits[11], 0);
  assert.equal(captured.pits[6], 12);
  assert.equal(captured.turn, 1);

  const endSetup = createMancala();
  endSetup.pits = [0, 0, 0, 0, 0, 1, 20, 1, 1, 0, 0, 0, 0, 25];
  const ended = applied(applyMancala(endSetup, 0, { pit: 5 }));

  assert.deepEqual(ended.pits, [0, 0, 0, 0, 0, 0, 21, 0, 0, 0, 0, 0, 0, 27]);
  assert.equal(ended.winner, 1);
  assert.equal(ended.draw, false);
  assert.equal(applyMancala(ended, ended.turn, { pit: 0 }).ok, false);
});

test('Battleship distinguishes hit, miss and sunk while redacting the opposing fleet', () => {
  const opening = createBattleship(0, [[[7, 8], [21]], [[0, 1], [14]]]);
  assert.deepEqual(redactBattleship(opening, 0).boards[1].ships.map((ship) => ship.cells), [[], []]);
  assert.deepEqual(redactBattleship(opening, 1).boards[1].ships.map((ship) => ship.cells), [[0, 1], [14]]);
  assert.equal(applyBattleship(opening, 0, { cell: 49 }).ok, false);
  assert.equal(applyBattleship(opening, 1, { cell: 0 }).ok, false);

  let board = applied(applyBattleship(opening, 0, { cell: 0 }));
  assert.deepEqual(board.lastShot, { by: 0, cell: 0, result: 'hit' });
  assert.deepEqual(board.boards[1].hits, [0]);
  assert.deepEqual(board.boards[1].shots, [0]);
  assert.equal(board.turn, 1);
  assert.deepEqual(redactBattleship(board, 0).boards[1].ships[0]?.cells, []);
  board = applied(applyBattleship(board, 1, { cell: 0 }));
  assert.deepEqual(board.lastShot, { by: 1, cell: 0, result: 'miss' });
  assert.equal(applyBattleship(board, 0, { cell: 0 }).ok, false);

  board = applied(applyBattleship(board, 0, { cell: 1 }));
  assert.equal(board.lastShot?.result, 'sunk');
  assert.deepEqual(redactBattleship(board, 0).boards[1].ships.map((ship) => ship.cells), [[0, 1], []]);

  board = applied(applyBattleship(board, 1, { cell: 2 }));
  board = applied(applyBattleship(board, 0, { cell: 14 }));
  assert.equal(board.winner, 0);
  assert.equal(applyBattleship(board, 1, { cell: 3 }).ok, false);
});
