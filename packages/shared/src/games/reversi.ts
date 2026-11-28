import { other, type Engine, type MoveResult, type PlayerIdx } from './types.js';

export type ReversiCell = PlayerIdx | null;

export interface ReversiState {
  board: ReversiCell[];
  turn: PlayerIdx;
  lastMove: number | null;
  passedLast: boolean;
  counts: [number, number];
  winner: PlayerIdx | null;
  draw: boolean;
}

export interface ReversiMove {
  cell: number;
}

const SIZE = 8;
const DIRS: readonly [number, number][] = [
  [-1, -1], [-1, 0], [-1, 1],
  [0, -1],           [0, 1],
  [1, -1],  [1, 0],  [1, 1],
];

function flipsFor(board: ReversiCell[], cell: number, player: PlayerIdx): number[] {
  if (cell < 0 || cell >= SIZE * SIZE || board[cell] !== null) return [];
  const r0 = Math.floor(cell / SIZE);
  const c0 = cell % SIZE;
  const opp = other(player);
  const flips: number[] = [];

  for (const [dr, dc] of DIRS) {
    const line: number[] = [];
    let r = r0 + dr;
    let c = c0 + dc;
    while (r >= 0 && r < SIZE && c >= 0 && c < SIZE) {
      const idx = r * SIZE + c;
      const v = board[idx];
      if (v === opp) {
        line.push(idx);
      } else if (v === player) {
        if (line.length > 0) flips.push(...line);
        break;
      } else {
        break;
      }
      r += dr;
      c += dc;
    }
  }
  return flips;
}

/** Return all legal cell indices for `player` on the given board. */
export function reversiLegalMoves(board: ReversiCell[], player: PlayerIdx): number[] {
  const moves: number[] = [];
  for (let i = 0; i < board.length; i++) {
    if (board[i] === null && flipsFor(board, i, player).length > 0) moves.push(i);
  }
  return moves;
}

function countDiscs(board: ReversiCell[]): [number, number] {
  let c0 = 0;
  let c1 = 0;
  for (const v of board) {
    if (v === 0) c0++;
    else if (v === 1) c1++;
  }
  return [c0, c1];
}

export function createReversi(first: PlayerIdx = 0): ReversiState {
  const board: ReversiCell[] = Array<ReversiCell>(SIZE * SIZE).fill(null);
  board[3 * SIZE + 3] = 1;
  board[3 * SIZE + 4] = 0;
  board[4 * SIZE + 3] = 0;
  board[4 * SIZE + 4] = 1;
  return {
    board,
    turn: first,
    lastMove: null,
    passedLast: false,
    counts: [2, 2],
    winner: null,
    draw: false,
  };
}

export function applyReversi(
  state: ReversiState,
  player: PlayerIdx,
  move: ReversiMove,
): MoveResult<ReversiState> {
  if (state.winner !== null || state.draw) return { ok: false, error: 'Game is over' };
  if (player !== state.turn) return { ok: false, error: 'Not your turn' };
  const cell = move.cell;
  if (!Number.isInteger(cell) || cell < 0 || cell >= SIZE * SIZE) {
    return { ok: false, error: 'Invalid square' };
  }
  if (state.board[cell] !== null) return { ok: false, error: 'Square is occupied' };

  const flips = flipsFor(state.board, cell, player);
  if (flips.length === 0) return { ok: false, error: 'Move must flip at least one disc' };

  const board = state.board.slice();
  board[cell] = player;
  for (const idx of flips) board[idx] = player;

  const counts = countDiscs(board);
  const opp = other(player);
  const oppMoves = reversiLegalMoves(board, opp);
  const selfMoves = oppMoves.length === 0 ? reversiLegalMoves(board, player) : [];

  let turn: PlayerIdx = opp;
  let passedLast = false;
  let winner: PlayerIdx | null = null;
  let draw = false;

  if (oppMoves.length > 0) {
    turn = opp;
  } else if (selfMoves.length > 0) {
    turn = player;
    passedLast = true;
  } else {
    if (counts[0] > counts[1]) winner = 0;
    else if (counts[1] > counts[0]) winner = 1;
    else draw = true;
  }

  return {
    ok: true,
    state: { board, turn, lastMove: cell, passedLast, counts, winner, draw },
  };
}

export const reversiEngine: Engine<ReversiState, ReversiMove> = {
  create: createReversi,
  apply: applyReversi,
};
