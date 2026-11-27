export type PlayerIdx = 0 | 1;

export type MoveResult<S> = { ok: true; state: S } | { ok: false; error: string };

/** Every game state carries its own outcome so clients can render without the engine. */
export interface Outcome {
  winner: PlayerIdx | null;
  draw: boolean;
}

export interface Engine<S extends Outcome, M> {
  /** `first` is the player index who moves first. */
  create(first: PlayerIdx): S;
  apply(state: S, who: PlayerIdx, move: M): MoveResult<S>;
}

export const isOver = (s: Outcome): boolean => s.winner !== null || s.draw;
export const other = (p: PlayerIdx): PlayerIdx => (p === 0 ? 1 : 0);
