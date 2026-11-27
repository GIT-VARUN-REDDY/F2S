import { test } from 'node:test';
import assert from 'node:assert/strict';
import { applyChess, createChess, type ChessState } from '../src/games/chess';

function mv(s: ChessState, who: 0 | 1, from: string, to: string, promotion?: 'q' | 'r' | 'b' | 'n'): ChessState {
  const r = applyChess(s, who, { from, to, promotion });
  assert.ok(r.ok, `${from}-${to} failed: ${!r.ok && r.error}`);
  return r.state;
}

test("chess: fool's mate ends in checkmate for black (player 1)", () => {
  let s = createChess();
  s = mv(s, 0, 'f2', 'f3');
  s = mv(s, 1, 'e7', 'e5');
  s = mv(s, 0, 'g2', 'g4');
  s = mv(s, 1, 'd8', 'h4');
  assert.equal(s.winner, 1);
  assert.equal(s.reason, 'checkmate');
  assert.equal(applyChess(s, 0, { from: 'a2', to: 'a3' }).ok, false);
});

test('chess: turn order and legality are enforced', () => {
  const s = createChess();
  assert.equal(applyChess(s, 1, { from: 'e7', to: 'e5' }).ok, false, 'black cannot open');
  assert.equal(applyChess(s, 0, { from: 'e2', to: 'e5' }).ok, false, 'pawns cannot jump three');
  assert.equal(applyChess(s, 0, { from: 'z9', to: 'e5' }).ok, false, 'bad square');
  const s1 = mv(s, 0, 'e2', 'e4');
  assert.equal(s1.turn, 'b');
  assert.deepEqual(s1.moves, ['e4']);
});

test('chess: promotion defaults to queen', () => {
  // White pawn on a7, black king far away; reach it by replaying a custom opening is long,
  // so assert the default via a short known line instead.
  let s = createChess();
  const line: Array<[0 | 1, string, string]> = [
    [0, 'a2', 'a4'], [1, 'b7', 'b5'], [0, 'a4', 'b5'], [1, 'a7', 'a6'],
    [0, 'b5', 'a6'], [1, 'g8', 'f6'], [0, 'a6', 'a7'], [1, 'f6', 'g8'],
  ];
  for (const [who, from, to] of line) s = mv(s, who, from, to);
  s = mv(s, 0, 'a7', 'b8'); // captures the knight on b8 and promotes (default queen)
  assert.ok(s.moves[s.moves.length - 1]!.includes('=Q'));
});
