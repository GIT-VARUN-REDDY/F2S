import assert from 'node:assert/strict';
import { describe, it } from 'node:test';
import {
  applyBattleship,
  applyCheckers,
  applyDots,
  applyMancala,
  applyReversi,
  checkersLegalMoves,
  createBattleship,
  createCheckers,
  createDots,
  createMancala,
  createReversi,
  redactBattleship,
  reversiLegalMoves,
  type CheckersState,
} from '../src/games/index.js';

describe('Reversi engine', () => {
  it('starts with 4 center discs and computes opening legal moves', () => {
    const s = createReversi(0);
    assert.deepEqual(s.counts, [2, 2]);
    assert.deepEqual(reversiLegalMoves(s.board, 0), [19, 26, 37, 44]);

    const bad = applyReversi(s, 0, { cell: 0 });
    assert.equal(bad.ok, false);

    const next = applyReversi(s, 0, { cell: 19 });
    assert.equal(next.ok, true);
    if (next.ok) {
      assert.deepEqual(next.state.counts, [4, 1]);
      assert.equal(next.state.board[27], 0);
      assert.equal(next.state.turn, 1);
    }
  });

  it('auto-passes when opponent has no legal move and crowns winner when full', () => {
    // Construct a near-full board where P1 has 0 legal moves after P0 plays cell 2, but P0 can finish.
    const board = Array<0 | 1 | null>(64).fill(0);
    board[0] = 0;
    board[1] = 1;
    board[2] = null; // P0 flips 1 -> all P0, no legal moves for anyone
    const state = {
      board,
      turn: 0 as const,
      lastMove: null,
      passedLast: false,
      counts: [62, 1] as [number, number],
      winner: null,
      draw: false,
    };
    const res = applyReversi(state, 0, { cell: 2 });
    assert.equal(res.ok, true);
    if (res.ok) {
      assert.equal(res.state.winner, 0);
      assert.equal(res.state.draw, false);
    }
  });
});

describe('Checkers engine', () => {
  it('enforces forced captures, multi-jump chains, and kinging', () => {
    const board: CheckersState['board'] = Array(64).fill(null);
    // P0 piece at (5,2)=42, P1 pieces at (4,3)=35 and (2,3)=19
    board[42] = { p: 0, k: false };
    board[35] = { p: 1, k: false };
    board[19] = { p: 1, k: false };
    // Non-capturing step (5,2)->(4,1)=33 should be rejected while jump (5,2)->(3,4)=28 exists
    const s: CheckersState = { board, turn: 0, chainAt: null, lastMove: null, winner: null, draw: false };
    assert.equal(applyCheckers(s, 0, { from: 42, to: 33 }).ok, false);
    assert.deepEqual(checkersLegalMoves(s), [{ from: 42, to: 28 }]);

    const jump1 = applyCheckers(s, 0, { from: 42, to: 28 });
    assert.equal(jump1.ok, true);
    if (jump1.ok) {
      assert.equal(jump1.state.board[35], null);
      assert.equal(jump1.state.chainAt, 28);
      assert.equal(jump1.state.turn, 0); // multi-jump stays on P0
      const jump2 = applyCheckers(jump1.state, 0, { from: 28, to: 10 }); // lands (1,2)
      assert.equal(jump2.ok, true);
      if (jump2.ok) {
        assert.equal(jump2.state.winner, 0); // P1 has 0 pieces left
      }
    }
  });

  it('promotes a piece to king on reaching the back rank', () => {
    const board: CheckersState['board'] = Array(64).fill(null);
    board[9] = { p: 0, k: false }; // (1,1) -> step to (0,0) or (0,2)=2? Dark squares: (0,1)=1! (1,0)=8 -> (0,1)=1
    board[9] = null;
    board[8] = { p: 0, k: false };
    board[21] = { p: 1, k: false };
    const s: CheckersState = { board, turn: 0, chainAt: null, lastMove: null, winner: null, draw: false };
    const res = applyCheckers(s, 0, { from: 8, to: 1 });
    assert.equal(res.ok, true);
    if (res.ok) {
      assert.deepEqual(res.state.board[1], { p: 0, k: true });
      assert.equal(res.state.turn, 1);
    }
  });
});

describe('Dots & Boxes engine', () => {
  it('grants an extra turn upon completing a box and records ownership', () => {
    let s = createDots(0);
    // Box (0,0) needs h[0], h[4], v[0], v[1]
    let r = applyDots(s, 0, { kind: 'h', idx: 0 });
    assert.equal(r.ok, true);
    s = r.ok ? r.state : s;
    assert.equal(s.turn, 1);

    r = applyDots(s, 1, { kind: 'h', idx: 4 });
    s = r.ok ? r.state : s;
    assert.equal(s.turn, 0);

    r = applyDots(s, 0, { kind: 'v', idx: 0 });
    s = r.ok ? r.state : s;
    assert.equal(s.turn, 1);

    r = applyDots(s, 1, { kind: 'v', idx: 1 }); // closes box 0 for player 1
    assert.equal(r.ok, true);
    if (r.ok) {
      assert.equal(r.state.boxes[0], 1);
      assert.deepEqual(r.state.scores, [0, 1]);
      assert.equal(r.state.turn, 1); // extra turn!
    }
  });
});

describe('Mancala engine', () => {
  it('awards extra turn when landing in own store and skips opponent store', () => {
    const s = createMancala(0);
    // Pit 2 has 4 stones -> lands in store 6
    const r = applyMancala(s, 0, { pit: 2 });
    assert.equal(r.ok, true);
    if (r.ok) {
      assert.equal(r.state.pits[6], 1);
      assert.equal(r.state.turn, 0);
      assert.equal(r.state.lastEvent, 'extra');
    }
  });

  it('captures opposite pit when landing in an empty own pit', () => {
    const s = createMancala(0);
    s.pits = [1, 0, 0, 0, 0, 1, 10, 0, 0, 0, 0, 5, 1, 10]; // pit 0 -> lands in pit 1 (empty), opposite 12-1=11 has 5 stones!
    const r = applyMancala(s, 0, { pit: 0 });
    assert.equal(r.ok, true);
    if (r.ok) {
      assert.equal(r.state.lastEvent, 'capture');
      assert.equal(r.state.pits[6], 16); // 10 + 1 + 5
      assert.equal(r.state.pits[1], 0);
      assert.equal(r.state.pits[11], 0);
      assert.equal(r.state.turn, 1);
    }
  });
});

describe('Battleship engine', () => {
  it('tracks hits, sinking, redacts un-sunk opponent ships, and reveals on win', () => {
    const s0 = createBattleship(0, [
      [[0, 1], [7, 8, 9]],
      [[0, 1], [14, 15]],
    ]);

    const redacted = redactBattleship(s0, 0);
    assert.deepEqual(redacted.boards[0].ships[0]?.cells, [0, 1]);
    assert.deepEqual(redacted.boards[1].ships[0]?.cells, []); // hidden from P0
    assert.deepEqual(redacted.boards[1].ships[1]?.cells, []);

    const m1 = applyBattleship(s0, 0, { cell: 0 });
    assert.equal(m1.ok, true);
    const s1 = m1.ok ? m1.state : s0;
    assert.equal(s1.lastShot?.result, 'hit');

    const redAfterHit = redactBattleship(s1, 0);
    assert.deepEqual(redAfterHit.boards[1].hits, [0]);
    assert.deepEqual(redAfterHit.boards[1].ships[0]?.cells, []); // still hidden until sunk

    const s2 = (applyBattleship(s1, 1, { cell: 48 }) as { ok: true; state: typeof s1 }).state;
    const s3 = (applyBattleship(s2, 0, { cell: 1 }) as { ok: true; state: typeof s1 }).state;
    assert.equal(s3.lastShot?.result, 'sunk');
    assert.deepEqual(redactBattleship(s3, 0).boards[1].ships[0]?.cells, [0, 1]); // sunk ship revealed

    const s4 = (applyBattleship(s3, 1, { cell: 47 }) as { ok: true; state: typeof s1 }).state;
    const s5 = (applyBattleship(s4, 0, { cell: 14 }) as { ok: true; state: typeof s1 }).state;
    const s6 = (applyBattleship(s5, 1, { cell: 46 }) as { ok: true; state: typeof s1 }).state;
    const win = applyBattleship(s6, 0, { cell: 15 });
    assert.equal(win.ok, true);
    if (win.ok) {
      assert.equal(win.state.winner, 0);
    }
  });
});

