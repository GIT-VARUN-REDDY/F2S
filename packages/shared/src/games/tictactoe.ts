import { type Engine, type MoveResult, type Outcome, type PlayerIdx, other } from './types.js';

/** Cell values: 0 empty, 1 = player 0's mark (X), 2 = player 1's mark (O). */
export type TttCell = 0 | 1 | 2;

export interface TicTacToeState extends Outcome {
  board: TttCell[];
  turn: PlayerIdx;
  winLine: number[] | null;
  lastMove: number | null;
}

export interface TicTacToeMove {
  cell: number;
}

const LINES = [
  [0, 1, 2],
  [3, 4, 5],
  [6, 7, 8],
  [0, 3, 6],
  [1, 4, 7],
  [2, 5, 8],
  [0, 4, 8],
  [2, 4, 6],
];

export function createTicTacToe(first: PlayerIdx = 0): TicTacToeState {
  return {
    board: Array(9).fill(0) as TttCell[],
    turn: first,
    winLine: null,
    lastMove: null,
    winner: null,
    draw: false,
  };
}

export function applyTicTacToe(
  s: TicTacToeState,
  who: PlayerIdx,
  move: TicTacToeMove,
): MoveResult<TicTacToeState> {
  if (s.winner !== null || s.draw) return { ok: false, error: 'Game is over' };
  if (who !== s.turn) return { ok: false, error: 'Not your turn' };
  const { cell } = move;
  if (!Number.isInteger(cell) || cell < 0 || cell > 8) return { ok: false, error: 'Invalid cell' };
  if (s.board[cell] !== 0) return { ok: false, error: 'Cell taken' };

  const board = s.board.slice() as TttCell[];
  const mark: TttCell = who === 0 ? 1 : 2;
  board[cell] = mark;

  const line = LINES.find(([a, b, c]) => board[a!] === mark && board[b!] === mark && board[c!] === mark) ?? null;
  const full = board.every((c) => c !== 0);

  return {
    ok: true,
    state: {
      board,
      turn: other(who),
      winLine: line,
      lastMove: cell,
      winner: line ? who : null,
      draw: !line && full,
    },
  };
}

export const ticTacToeEngine: Engine<TicTacToeState, TicTacToeMove> = {
  create: createTicTacToe,
  apply: applyTicTacToe,
};
