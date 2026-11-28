import { other, type Engine, type MoveResult, type PlayerIdx } from './types.js';

export interface CheckerPiece {
  p: PlayerIdx;
  k: boolean;
}

export interface CheckersState {
  board: (CheckerPiece | null)[];
  turn: PlayerIdx;
  /** When non-null, only a continuation capture from this square is allowed. */
  chainAt: number | null;
  lastMove: [number, number] | null;
  winner: PlayerIdx | null;
  draw: boolean;
}

export interface CheckersMove {
  from: number;
  to: number;
}

const SIZE = 8;

function forwardDirs(p: PlayerIdx): number[] {
  return p === 0 ? [-1] : [1];
}

function rowDirs(piece: CheckerPiece): number[] {
  return piece.k ? [-1, 1] : forwardDirs(piece.p);
}

function capturesFrom(board: (CheckerPiece | null)[], from: number): CheckersMove[] {
  const piece = board[from];
  if (!piece) return [];
  const r0 = Math.floor(from / SIZE);
  const c0 = from % SIZE;
  const opp = other(piece.p);
  const out: CheckersMove[] = [];

  for (const dr of rowDirs(piece)) {
    for (const dc of [-1, 1]) {
      const mr = r0 + dr;
      const mc = c0 + dc;
      const tr = r0 + dr * 2;
      const tc = c0 + dc * 2;
      if (tr < 0 || tr >= SIZE || tc < 0 || tc >= SIZE) continue;
      const mid = mr * SIZE + mc;
      const to = tr * SIZE + tc;
      if (board[mid]?.p === opp && board[to] === null) {
        out.push({ from, to });
      }
    }
  }
  return out;
}

function stepsFrom(board: (CheckerPiece | null)[], from: number): CheckersMove[] {
  const piece = board[from];
  if (!piece) return [];
  const r0 = Math.floor(from / SIZE);
  const c0 = from % SIZE;
  const out: CheckersMove[] = [];

  for (const dr of rowDirs(piece)) {
    for (const dc of [-1, 1]) {
      const tr = r0 + dr;
      const tc = c0 + dc;
      if (tr < 0 || tr >= SIZE || tc < 0 || tc >= SIZE) continue;
      const to = tr * SIZE + tc;
      if (board[to] === null) out.push({ from, to });
    }
  }
  return out;
}

/** Return all legal moves for the active player, respecting forced captures and multi-jump chains. */
export function checkersLegalMoves(state: CheckersState): CheckersMove[] {
  if (state.winner !== null || state.draw) return [];
  if (state.chainAt !== null) return capturesFrom(state.board, state.chainAt);

  const captures: CheckersMove[] = [];
  const steps: CheckersMove[] = [];
  for (let i = 0; i < state.board.length; i++) {
    const piece = state.board[i];
    if (!piece || piece.p !== state.turn) continue;
    captures.push(...capturesFrom(state.board, i));
    if (captures.length === 0) steps.push(...stepsFrom(state.board, i));
  }
  return captures.length > 0 ? captures : steps;
}

export function createCheckers(first: PlayerIdx = 0): CheckersState {
  const board: (CheckerPiece | null)[] = Array<CheckerPiece | null>(SIZE * SIZE).fill(null);
  for (let r = 0; r < SIZE; r++) {
    for (let c = 0; c < SIZE; c++) {
      if ((r + c) % 2 !== 1) continue;
      if (r < 3) board[r * SIZE + c] = { p: 1, k: false };
      else if (r > 4) board[r * SIZE + c] = { p: 0, k: false };
    }
  }
  return {
    board,
    turn: first,
    chainAt: null,
    lastMove: null,
    winner: null,
    draw: false,
  };
}

export function applyCheckers(
  state: CheckersState,
  player: PlayerIdx,
  move: CheckersMove,
): MoveResult<CheckersState> {
  if (state.winner !== null || state.draw) return { ok: false, error: 'Game is over' };
  if (player !== state.turn) return { ok: false, error: 'Not your turn' };

  const legal = checkersLegalMoves(state);
  const match = legal.find((m) => m.from === move.from && m.to === move.to);
  if (!match) {
    return {
      ok: false,
      error: state.chainAt !== null ? 'Must continue jumping with the active piece' : 'Illegal move',
    };
  }

  const piece = state.board[move.from]!;
  const r1 = Math.floor(move.from / SIZE);
  const c1 = move.from % SIZE;
  const r2 = Math.floor(move.to / SIZE);
  const c2 = move.to % SIZE;
  const isCapture = Math.abs(r2 - r1) === 2;

  const board = state.board.slice();
  board[move.from] = null;
  if (isCapture) {
    const mid = ((r1 + r2) / 2) * SIZE + (c1 + c2) / 2;
    board[mid] = null;
  }

  const reachedCrown = (piece.p === 0 && r2 === 0) || (piece.p === 1 && r2 === SIZE - 1);
  const promotedNow = !piece.k && reachedCrown;
  board[move.to] = { p: piece.p, k: piece.k || reachedCrown };

  // Newly crowned pieces end their turn immediately per standard American Checkers rules.
  if (isCapture && !promotedNow && capturesFrom(board, move.to).length > 0) {
    return {
      ok: true,
      state: {
        board,
        turn: player,
        chainAt: move.to,
        lastMove: [move.from, move.to],
        winner: null,
        draw: false,
      },
    };
  }

  const nextTurn = other(player);
  const nextProbe: CheckersState = {
    board,
    turn: nextTurn,
    chainAt: null,
    lastMove: [move.from, move.to],
    winner: null,
    draw: false,
  };
  const nextMoves = checkersLegalMoves(nextProbe);

  return {
    ok: true,
    state: {
      ...nextProbe,
      winner: nextMoves.length === 0 ? player : null,
    },
  };
}

export const checkersEngine: Engine<CheckersState, CheckersMove> = {
  create: createCheckers,
  apply: applyCheckers,
};
