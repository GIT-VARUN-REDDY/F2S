import { other, type Engine, type MoveResult, type PlayerIdx } from './types.js';

export const DOTS_GRID = 5; // 5x5 dots -> 4x4 = 16 boxes
export const DOTS_BOXES = DOTS_GRID - 1;
export const DOTS_H_COUNT = DOTS_GRID * DOTS_BOXES; // 20
export const DOTS_V_COUNT = DOTS_BOXES * DOTS_GRID; // 20

export interface DotsState {
  /** Horizontal edges: 5 rows x 4 cols (20 edges). */
  h: boolean[];
  /** Vertical edges: 4 rows x 5 cols (20 edges). */
  v: boolean[];
  /** Owner of each 4x4 box (16 boxes). */
  boxes: (PlayerIdx | null)[];
  scores: [number, number];
  turn: PlayerIdx;
  lastEdge: { kind: 'h' | 'v'; idx: number } | null;
  winner: PlayerIdx | null;
  draw: boolean;
}

export interface DotsMove {
  kind: 'h' | 'v';
  idx: number;
}

function isBoxClosed(h: boolean[], v: boolean[], r: number, c: number): boolean {
  return (
    h[r * DOTS_BOXES + c]! &&
    h[(r + 1) * DOTS_BOXES + c]! &&
    v[r * DOTS_GRID + c]! &&
    v[r * DOTS_GRID + c + 1]!
  );
}

function adjacentBoxes(kind: 'h' | 'v', idx: number): [number, number][] {
  const out: [number, number][] = [];
  if (kind === 'h') {
    const r = Math.floor(idx / DOTS_BOXES);
    const c = idx % DOTS_BOXES;
    if (r > 0) out.push([r - 1, c]);
    if (r < DOTS_BOXES) out.push([r, c]);
  } else {
    const r = Math.floor(idx / DOTS_GRID);
    const c = idx % DOTS_GRID;
    if (c > 0) out.push([r, c - 1]);
    if (c < DOTS_BOXES) out.push([r, c]);
  }
  return out;
}

export function createDots(first: PlayerIdx = 0): DotsState {
  return {
    h: Array<boolean>(DOTS_H_COUNT).fill(false),
    v: Array<boolean>(DOTS_V_COUNT).fill(false),
    boxes: Array<PlayerIdx | null>(DOTS_BOXES * DOTS_BOXES).fill(null),
    scores: [0, 0],
    turn: first,
    lastEdge: null,
    winner: null,
    draw: false,
  };
}

export function applyDots(
  state: DotsState,
  player: PlayerIdx,
  move: DotsMove,
): MoveResult<DotsState> {
  if (state.winner !== null || state.draw) return { ok: false, error: 'Game is over' };
  if (player !== state.turn) return { ok: false, error: 'Not your turn' };

  const limit = move.kind === 'h' ? DOTS_H_COUNT : DOTS_V_COUNT;
  if (!Number.isInteger(move.idx) || move.idx < 0 || move.idx >= limit) {
    return { ok: false, error: 'Invalid edge' };
  }

  const edges = move.kind === 'h' ? state.h : state.v;
  if (edges[move.idx]) return { ok: false, error: 'Edge is already drawn' };

  const h = move.kind === 'h' ? state.h.slice() : state.h.slice();
  const v = move.kind === 'v' ? state.v.slice() : state.v.slice();
  if (move.kind === 'h') h[move.idx] = true;
  else v[move.idx] = true;

  const boxes = state.boxes.slice();
  const scores: [number, number] = [state.scores[0], state.scores[1]];
  let gained = 0;

  for (const [r, c] of adjacentBoxes(move.kind, move.idx)) {
    const b = r * DOTS_BOXES + c;
    if (boxes[b] === null && isBoxClosed(h, v, r, c)) {
      boxes[b] = player;
      scores[player]++;
      gained++;
    }
  }

  const totalClaimed = scores[0] + scores[1];
  const complete = totalClaimed === DOTS_BOXES * DOTS_BOXES;
  let winner: PlayerIdx | null = null;
  let draw = false;

  if (complete) {
    if (scores[0] > scores[1]) winner = 0;
    else if (scores[1] > scores[0]) winner = 1;
    else draw = true;
  }

  return {
    ok: true,
    state: {
      h,
      v,
      boxes,
      scores,
      turn: complete || gained > 0 ? player : other(player),
      lastEdge: move,
      winner,
      draw,
    },
  };
}

export const dotsEngine: Engine<DotsState, DotsMove> = {
  create: createDots,
  apply: applyDots,
};
