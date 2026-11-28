import type { ReactNode } from 'react';
import { DOTS_BOXES, DOTS_GRID, isOver, type DotsMove, type DotsState, type PlayerIdx } from '@f2s/shared';

interface Props {
  state: DotsState;
  me: PlayerIdx;
  onMove: (move: DotsMove) => void;
}

export function DotsBoard({ state, me, onMove }: Props) {
  const over = isOver(state);
  const myTurn = state.turn === me && !over;
  const cells: ReactNode[] = [];

  for (let gr = 0; gr < DOTS_GRID * 2 - 1; gr++) {
    for (let gc = 0; gc < DOTS_GRID * 2 - 1; gc++) {
      const rEven = gr % 2 === 0;
      const cEven = gc % 2 === 0;
      const r = Math.floor(gr / 2);
      const c = Math.floor(gc / 2);

      if (rEven && cEven) {
        cells.push(<span key={`d-${r}-${c}`} className="dots__dot" aria-hidden="true" />);
      } else if (rEven && !cEven) {
        const idx = r * DOTS_BOXES + c;
        const drawn = state.h[idx]!;
        const isLast = state.lastEdge?.kind === 'h' && state.lastEdge.idx === idx;
        cells.push(
          <button
            key={`h-${idx}`}
            type="button"
            disabled={!myTurn || drawn}
            className={`dots__edge is-h ${drawn ? 'is-drawn' : 'is-open'} ${isLast ? 'is-last' : ''}`}
            aria-label={`Horizontal line row ${r + 1} column ${c + 1}${drawn ? ', claimed' : ''}`}
            onClick={() => onMove({ kind: 'h', idx })}
          />,
        );
      } else if (!rEven && cEven) {
        const idx = r * DOTS_GRID + c;
        const drawn = state.v[idx]!;
        const isLast = state.lastEdge?.kind === 'v' && state.lastEdge.idx === idx;
        cells.push(
          <button
            key={`v-${idx}`}
            type="button"
            disabled={!myTurn || drawn}
            className={`dots__edge is-v ${drawn ? 'is-drawn' : 'is-open'} ${isLast ? 'is-last' : ''}`}
            aria-label={`Vertical line row ${r + 1} column ${c + 1}${drawn ? ', claimed' : ''}`}
            onClick={() => onMove({ kind: 'v', idx })}
          />,
        );
      } else {
        const b = r * DOTS_BOXES + c;
        const owner = state.boxes[b];
        cells.push(
          <div
            key={`b-${b}`}
            className={`dots__box ${owner !== null ? `is-p${owner}` : ''}`}
            aria-label={owner !== null ? `Box owned by player ${owner + 1}` : 'Open box'}
          >
            {owner !== null && <span className="dots__mark">{owner === 0 ? '◆' : '●'}</span>}
          </div>,
        );
      }
    }
  }

  return (
    <div className="dots">
      <div className="dots__hud">
        <span className={`dots__score is-p0 ${state.turn === 0 && !over ? 'is-active' : ''}`}>
          ◆ Tide: {state.scores[0]}
        </span>
        <span className="dots__sub">Close a box for another turn</span>
        <span className={`dots__score is-p1 ${state.turn === 1 && !over ? 'is-active' : ''}`}>
          ● Ember: {state.scores[1]}
        </span>
      </div>

      <div className={`dots__board ${myTurn ? 'is-my-turn' : ''}`} role="grid" aria-label="Dots and Boxes board">
        {cells}
      </div>
    </div>
  );
}
