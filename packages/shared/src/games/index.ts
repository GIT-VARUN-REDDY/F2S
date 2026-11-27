export * from './types.js';
export * from './tictactoe.js';
export * from './connect4.js';
export * from './chess.js';
export * from './pong.js';

import type { GameType } from '../constants.js';
import type { TicTacToeState, TicTacToeMove } from './tictactoe.js';
import type { Connect4State, Connect4Move } from './connect4.js';
import type { ChessState, ChessMove } from './chess.js';
import type { PongState } from './pong.js';

export interface GameStateMap {
  tictactoe: TicTacToeState;
  connect4: Connect4State;
  chess: ChessState;
  pong: PongState;
}

export interface GameMoveMap {
  tictactoe: TicTacToeMove;
  connect4: Connect4Move;
  chess: ChessMove;
}

interface SnapshotBase {
  players: [string, string];
  startedAt: number;
  /** Increments with each rematch; also changes whenever a new game starts. */
  round: number;
  status: 'playing' | 'over';
}

export type GameSnapshot = {
  [K in GameType]: SnapshotBase & { type: K; state: GameStateMap[K] };
}[GameType];
