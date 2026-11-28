import { other, type Engine, type MoveResult, type PlayerIdx } from './types.js';

export const BS_SIZE = 7;

export interface BattleshipShip {
  id: number;
  name: string;
  length: number;
  /** Empty array when redacted from opponent before the ship is sunk. */
  cells: number[];
  sunk: boolean;
}

export interface BattleshipBoard {
  ships: BattleshipShip[];
  /** Cell indices fired at this board. */
  shots: number[];
  /** Subset of `shots` that hit a ship. */
  hits: number[];
}

export interface BattleshipState {
  boards: [BattleshipBoard, BattleshipBoard];
  turn: PlayerIdx;
  lastShot: {
    by: PlayerIdx;
    cell: number;
    result: 'miss' | 'hit' | 'sunk';
    shipName?: string;
  } | null;
  winner: PlayerIdx | null;
  draw: boolean;
}

export interface BattleshipMove {
  cell: number;
}

const FLEET_SPEC: readonly { name: string; length: number }[] = [
  { name: 'Carrier', length: 4 },
  { name: 'Cruiser', length: 3 },
  { name: 'Destroyer', length: 2 },
  { name: 'Scout', length: 2 },
];

function placeFleet(): BattleshipShip[] {
  const occupied = new Set<number>();
  const ships: BattleshipShip[] = [];

  for (let id = 0; id < FLEET_SPEC.length; id++) {
    const spec = FLEET_SPEC[id]!;
    let placed: number[] | null = null;

    for (let attempt = 0; attempt < 200; attempt++) {
      const horiz = Math.random() < 0.5;
      const r0 = Math.floor(Math.random() * (horiz ? BS_SIZE : BS_SIZE - spec.length + 1));
      const c0 = Math.floor(Math.random() * (horiz ? BS_SIZE - spec.length + 1 : BS_SIZE));
      const cells: number[] = [];
      let clash = false;
      for (let k = 0; k < spec.length; k++) {
        const idx = (horiz ? r0 : r0 + k) * BS_SIZE + (horiz ? c0 + k : c0);
        if (occupied.has(idx)) {
          clash = true;
          break;
        }
        cells.push(idx);
      }
      if (!clash) {
        for (const idx of cells) occupied.add(idx);
        placed = cells;
        break;
      }
    }

    if (!placed) {
      // Deterministic fallback row if random attempts collide
      const cells: number[] = [];
      for (let r = 0; r < BS_SIZE && cells.length === 0; r++) {
        for (let c = 0; c <= BS_SIZE - spec.length; c++) {
          const cand = Array.from({ length: spec.length }, (_, k) => r * BS_SIZE + c + k);
          if (cand.every((idx) => !occupied.has(idx))) {
            for (const idx of cand) occupied.add(idx);
            cells.push(...cand);
            break;
          }
        }
      }
      placed = cells;
    }

    ships.push({ id, name: spec.name, length: spec.length, cells: placed, sunk: false });
  }

  return ships;
}

export function makeBattleshipBoard(ships?: BattleshipShip[]): BattleshipBoard {
  return { ships: ships ?? placeFleet(), shots: [], hits: [] };
}

export function createBattleship(
  first: PlayerIdx = 0,
  customFleets?: [number[][], number[][]],
): BattleshipState {
  const fromCells = (fleet: number[][]): BattleshipShip[] =>
    fleet.map((cells, id) => ({
      id,
      name: FLEET_SPEC[id]?.name ?? `Ship ${id + 1}`,
      length: cells.length,
      cells: cells.slice(),
      sunk: false,
    }));

  return {
    boards: [
      makeBattleshipBoard(customFleets ? fromCells(customFleets[0]) : undefined),
      makeBattleshipBoard(customFleets ? fromCells(customFleets[1]) : undefined),
    ],
    turn: first,
    lastShot: null,
    winner: null,
    draw: false,
  };
}

export function applyBattleship(
  state: BattleshipState,
  player: PlayerIdx,
  move: BattleshipMove,
): MoveResult<BattleshipState> {
  if (state.winner !== null || state.draw) return { ok: false, error: 'Game is over' };
  if (player !== state.turn) return { ok: false, error: 'Not your turn' };

  const cell = move.cell;
  if (!Number.isInteger(cell) || cell < 0 || cell >= BS_SIZE * BS_SIZE) {
    return { ok: false, error: 'Invalid coordinate' };
  }

  const targetIdx = other(player);
  const target = state.boards[targetIdx];
  if (target.shots.includes(cell)) return { ok: false, error: 'Already fired at that square' };

  const shots = [...target.shots, cell];
  const hitShip = target.ships.find((s) => s.cells.includes(cell));
  const hits = hitShip ? [...target.hits, cell] : target.hits.slice();

  let sunkName: string | undefined;
  const ships = target.ships.map((s) => {
    if (s.id !== hitShip?.id) return s;
    const sunk = s.cells.every((c) => shots.includes(c));
    if (sunk) sunkName = s.name;
    return { ...s, sunk };
  });

  const nextTarget: BattleshipBoard = { ships, shots, hits };
  const boards: [BattleshipBoard, BattleshipBoard] =
    targetIdx === 0 ? [nextTarget, state.boards[1]] : [state.boards[0], nextTarget];

  const allSunk = ships.every((s) => s.sunk);

  return {
    ok: true,
    state: {
      boards,
      turn: targetIdx,
      lastShot: {
        by: player,
        cell,
        result: sunkName ? 'sunk' : hitShip ? 'hit' : 'miss',
        ...(sunkName ? { shipName: sunkName } : {}),
      },
      winner: allSunk ? player : null,
      draw: false,
    },
  };
}

/** Hide un-sunk opponent ship coordinates from `viewerIdx` until the game ends. */
export function redactBattleship(state: BattleshipState, viewerIdx: PlayerIdx): BattleshipState {
  if (state.winner !== null || state.draw) return state;
  const oppIdx = other(viewerIdx);
  const opp = state.boards[oppIdx];
  const safeOpp: BattleshipBoard = {
    shots: opp.shots.slice(),
    hits: opp.hits.slice(),
    ships: opp.ships.map((s) => ({
      ...s,
      cells: s.sunk ? s.cells.slice() : [],
    })),
  };
  return {
    ...state,
    boards: oppIdx === 0 ? [safeOpp, state.boards[1]] : [state.boards[0], safeOpp],
  };
}

export const battleshipEngine: Engine<BattleshipState, BattleshipMove> = {
  create: (first) => createBattleship(first),
  apply: applyBattleship,
};
