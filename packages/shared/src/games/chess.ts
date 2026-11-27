import { Chess } from 'chess.js';
import type { Engine, MoveResult, Outcome, PlayerIdx } from './types.js';

/** Player 0 always plays white. The server swaps the player order between rematches. */
export interface ChessState extends Outcome {
  /** SAN history; the source of truth (lets us detect repetition by replaying). */
  moves: string[];
  fen: string;
  turn: 'w' | 'b';
  lastMove: { from: string; to: string } | null;
  inCheck: boolean;
  /** from-square -> reachable to-squares for the side to move (empty once the game is over). */
  legal: Record<string, string[]>;
  reason: 'checkmate' | 'stalemate' | 'insufficient' | 'repetition' | 'fifty' | 'draw' | null;
}

export interface ChessMove {
  from: string;
  to: string;
  promotion?: 'q' | 'r' | 'b' | 'n';
}

const SQUARE = /^[a-h][1-8]$/;

function legalMap(g: Chess): Record<string, string[]> {
  const out: Record<string, string[]> = {};
  for (const m of g.moves({ verbose: true })) (out[m.from] ??= []).push(m.to);
  return out;
}

export function createChess(_first: PlayerIdx = 0): ChessState {
  const g = new Chess();
  return {
    moves: [],
    fen: g.fen(),
    turn: 'w',
    lastMove: null,
    inCheck: false,
    legal: legalMap(g),
    reason: null,
    winner: null,
    draw: false,
  };
}

function replay(moves: string[]): Chess {
  const g = new Chess();
  for (const san of moves) g.move(san);
  return g;
}

export function applyChess(s: ChessState, who: PlayerIdx, move: ChessMove): MoveResult<ChessState> {
  if (s.winner !== null || s.draw) return { ok: false, error: 'Game is over' };
  const expected: PlayerIdx = s.turn === 'w' ? 0 : 1;
  if (who !== expected) return { ok: false, error: 'Not your turn' };
  if (!SQUARE.test(move.from) || !SQUARE.test(move.to)) return { ok: false, error: 'Invalid square' };

  const g = replay(s.moves);
  const piece = g.get(move.from as Parameters<Chess['get']>[0]);
  const promotes = piece?.type === 'p' && (move.to[1] === '8' || move.to[1] === '1');

  let made;
  try {
    made = g.move({
      from: move.from,
      to: move.to,
      promotion: promotes ? (move.promotion ?? 'q') : undefined,
    });
  } catch {
    return { ok: false, error: 'Illegal move' };
  }
  if (!made) return { ok: false, error: 'Illegal move' };

  let reason: ChessState['reason'] = null;
  let winner: PlayerIdx | null = null;
  let draw = false;
  if (g.isCheckmate()) {
    reason = 'checkmate';
    winner = who;
  } else if (g.isStalemate()) {
    reason = 'stalemate';
    draw = true;
  } else if (g.isInsufficientMaterial()) {
    reason = 'insufficient';
    draw = true;
  } else if (g.isThreefoldRepetition()) {
    reason = 'repetition';
    draw = true;
  } else if (g.isDraw()) {
    reason = 'fifty';
    draw = true;
  }

  return {
    ok: true,
    state: {
      moves: [...s.moves, made.san],
      fen: g.fen(),
      turn: g.turn(),
      lastMove: { from: made.from, to: made.to },
      inCheck: g.inCheck(),
      legal: legalMap(g),
      reason,
      winner,
      draw,
    },
  };
}

export const chessEngine: Engine<ChessState, ChessMove> = {
  create: createChess,
  apply: applyChess,
};
