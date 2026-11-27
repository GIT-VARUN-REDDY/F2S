export * from './types';
export * from './tictactoe';
export * from './connect4';
export * from './chess';
export * from './pong';

import type { GameType } from '../constants';
import type { TicTacToeState, TicTacToeMove } from './tictactoe';
import type { Connect4State, Connect4Move } from './connect4';
import type { ChessState, ChessMove } from './chess';
import type { PongState } from './pong';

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
