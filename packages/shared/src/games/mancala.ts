import { other, type Engine, type MoveResult, type PlayerIdx } from './types.js';

export interface MancalaState {
  /** 0..5 = P0 pits, 6 = P0 store, 7..12 = P1 pits, 13 = P1 store. */
  pits: number[];
  turn: PlayerIdx;
  lastPit: number | null;
  lastEvent: 'move' | 'extra' | 'capture' | null;
  winner: PlayerIdx | null;
  draw: boolean;
}

export interface MancalaMove {
  pit: number;
}

export const P0_STORE = 6;
export const P1_STORE = 13;

function storeFor(p: PlayerIdx): number {
  return p === 0 ? P0_STORE : P1_STORE;
}

function isOwnPit(p: PlayerIdx, idx: number): boolean {
  return p === 0 ? idx >= 0 && idx < 6 : idx >= 7 && idx < 13;
}

function sideSum(pits: number[], p: PlayerIdx): number {
  const start = p === 0 ? 0 : 7;
  let sum = 0;
  for (let i = 0; i < 6; i++) sum += pits[start + i]!;
  return sum;
}

export function createMancala(first: PlayerIdx = 0): MancalaState {
  return {
    pits: [4, 4, 4, 4, 4, 4, 0, 4, 4, 4, 4, 4, 4, 0],
    turn: first,
    lastPit: null,
    lastEvent: null,
    winner: null,
    draw: false,
  };
}

export function applyMancala(
  state: MancalaState,
  player: PlayerIdx,
  move: MancalaMove,
): MoveResult<MancalaState> {
  if (state.winner !== null || state.draw) return { ok: false, error: 'Game is over' };
  if (player !== state.turn) return { ok: false, error: 'Not your turn' };

  const pit = move.pit;
  if (!Number.isInteger(pit) || !isOwnPit(player, pit)) {
    return { ok: false, error: 'Pick one of your own pits' };
  }

  let stones = state.pits[pit]!;
  if (stones <= 0) return { ok: false, error: 'That pit is empty' };

  const pits = state.pits.slice();
  pits[pit] = 0;

  const ownStore = storeFor(player);
  const oppStore = storeFor(other(player));

  let idx = pit;
  while (stones > 0) {
    idx = (idx + 1) % 14;
    if (idx === oppStore) continue;
    pits[idx]!++;
    stones--;
  }

  let lastEvent: 'move' | 'extra' | 'capture' = 'move';
  let nextTurn: PlayerIdx = other(player);

  if (idx === ownStore) {
    lastEvent = 'extra';
    nextTurn = player;
  } else if (isOwnPit(player, idx) && pits[idx] === 1) {
    const opposite = 12 - idx;
    if (pits[opposite]! > 0) {
      pits[ownStore]! += 1 + pits[opposite]!;
      pits[idx] = 0;
      pits[opposite] = 0;
      lastEvent = 'capture';
    }
  }

  let winner: PlayerIdx | null = null;
  let draw = false;

  if (sideSum(pits, 0) === 0 || sideSum(pits, 1) === 0) {
    pits[P0_STORE]! += sideSum(pits, 0);
    pits[P1_STORE]! += sideSum(pits, 1);
    for (let i = 0; i < 6; i++) {
      pits[i] = 0;
      pits[7 + i] = 0;
    }
    if (pits[P0_STORE]! > pits[P1_STORE]!) winner = 0;
    else if (pits[P1_STORE]! > pits[P0_STORE]!) winner = 1;
    else draw = true;
  }

  return {
    ok: true,
    state: {
      pits,
      turn: nextTurn,
      lastPit: pit,
      lastEvent,
      winner,
      draw,
    },
  };
}

export const mancalaEngine: Engine<MancalaState, MancalaMove> = {
  create: createMancala,
  apply: applyMancala,
};
