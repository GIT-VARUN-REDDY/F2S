import { type Engine, type MoveResult, type Outcome, type PlayerIdx, other } from './types.js';

export const C4_ROWS = 6;
export const C4_COLS = 7;

/** Cell values: 0 empty, 1 = player 0's disc, 2 = player 1's disc. Row 0 is the top. */
export type C4Cell = 0 | 1 | 2;

export interface Connect4State extends Outcome {
  board: C4Cell[];
  turn: PlayerIdx;
  winLine: number[] | null;
  lastMove: number | null;
}

export interface Connect4Move {
  col: number;
}

export function createConnect4(first: PlayerIdx = 0): Connect4State {
  return {
    board: Array(C4_ROWS * C4_COLS).fill(0) as C4Cell[],
    turn: first,
    winLine: null,
    lastMove: null,
    winner: null,
    draw: false,
  };
}

const DIRS: Array<[number, number]> = [
  [0, 1],
  [1, 0],
  [1, 1],
  [1, -1],
];

function findWin(board: C4Cell[], idx: number): number[] | null {
  const mark = board[idx];
  if (!mark) return null;
  const r0 = Math.floor(idx / C4_COLS);
  const c0 = idx % C4_COLS;
  for (const [dr, dc] of DIRS) {
    const line = [idx];
    for (const sign of [1, -1]) {
      let r = r0 + dr * sign;
      let c = c0 + dc * sign;
      while (r >= 0 && r < C4_ROWS && c >= 0 && c < C4_COLS && board[r * C4_COLS + c] === mark) {
        line.push(r * C4_COLS + c);
        r += dr * sign;
        c += dc * sign;
      }
    }
    if (line.length >= 4) return line.sort((a, b) => a - b);
  }
  return null;
}

export function applyConnect4(
  s: Connect4State,
  who: PlayerIdx,
  move: Connect4Move,
): MoveResult<Connect4State> {
  if (s.winner !== null || s.draw) return { ok: false, error: 'Game is over' };
  if (who !== s.turn) return { ok: false, error: 'Not your turn' };
  const { col } = move;
  if (!Number.isInteger(col) || col < 0 || col >= C4_COLS) return { ok: false, error: 'Invalid column' };

  let row = -1;
  for (let r = C4_ROWS - 1; r >= 0; r--) {
    if (s.board[r * C4_COLS + col] === 0) {
      row = r;
      break;
    }
  }
  if (row === -1) return { ok: false, error: 'Column is full' };

  const board = s.board.slice() as C4Cell[];
  const idx = row * C4_COLS + col;
  board[idx] = who === 0 ? 1 : 2;
  const winLine = findWin(board, idx);
  const full = board.every((c) => c !== 0);

  return {
    ok: true,
    state: {
      board,
      turn: other(who),
      winLine,
      lastMove: idx,
      winner: winLine ? who : null,
      draw: !winLine && full,
    },
  };
}

export const connect4Engine: Engine<Connect4State, Connect4Move> = {
  create: createConnect4,
  apply: applyConnect4,
};
