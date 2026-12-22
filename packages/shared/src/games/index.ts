export * from './types.js';
export * from './tictactoe.js';
export * from './connect4.js';
export * from './chess.js';
export * from './pong.js';
export * from './reversi.js';
export * from './checkers.js';
export * from './dots.js';
export * from './mancala.js';
export * from './battleship.js';

import type { GameType } from '../constants.js';
import type { TicTacToeState, TicTacToeMove } from './tictactoe.js';
import type { Connect4State, Connect4Move } from './connect4.js';
import type { ChessState, ChessMove } from './chess.js';
import type { PongState } from './pong.js';
import type { ReversiState, ReversiMove } from './reversi.js';
import type { CheckersState, CheckersMove } from './checkers.js';
import type { DotsState, DotsMove } from './dots.js';
import type { MancalaState, MancalaMove } from './mancala.js';
import type { BattleshipState, BattleshipMove } from './battleship.js';

export interface GameStateMap {
  tictactoe: TicTacToeState;
  connect4: Connect4State;
  chess: ChessState;
  pong: PongState;
  reversi: ReversiState;
  checkers: CheckersState;
  dots: DotsState;
  mancala: MancalaState;
  battleship: BattleshipState;
}

export interface GameMoveMap {
  tictactoe: TicTacToeMove;
  connect4: Connect4Move;
  chess: ChessMove;
  reversi: ReversiMove;
  checkers: CheckersMove;
  dots: DotsMove;
  mancala: MancalaMove;
  battleship: BattleshipMove;
}

interface SnapshotBase {
  players: [string, string];
  startedAt: number;
  /** Starts at one for each new invitation and increments on rematch. */
  round: number;
  /** Wins indexed by current player order; includes the current round once complete. */
  series?: { wins: [number, number]; draws: number };
  status: 'playing' | 'over';
}

export type GameSnapshot = {
  [K in GameType]: SnapshotBase & { type: K; state: GameStateMap[K] };
}[GameType];
