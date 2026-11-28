import { isOver, reversiLegalMoves, type PlayerIdx, type ReversiMove, type ReversiState } from '@f2s/shared';

interface Props {
  state: ReversiState;
  me: PlayerIdx;
  onMove: (move: ReversiMove) => void;
}

export function ReversiBoard({ state, me, onMove }: Props) {
  const over = isOver(state);
  const myTurn = state.turn === me && !over;
  const legal = myTurn ? new Set(reversiLegalMoves(state.board, me)) : new Set<number>();

  return (
    <div className="rev">
      <div className="rev__hud">
        <span className={`rev__score is-p0 ${state.turn === 0 && !over ? 'is-active' : ''}`}>
          <span className="rev__pip is-p0" aria-hidden="true" />
          Tide {state.counts[0]}
        </span>
        {state.passedLast && !over && <span className="rev__pass">Auto-pass</span>}
        <span className={`rev__score is-p1 ${state.turn === 1 && !over ? 'is-active' : ''}`}>
          Ember {state.counts[1]}
          <span className="rev__pip is-p1" aria-hidden="true" />
        </span>
      </div>

      <div className="rev__board" role="grid" aria-label="Reversi board">
        {state.board.map((v, i) => {
          const canPlay = legal.has(i);
          const isLast = state.lastMove === i;
          const r = Math.floor(i / 8) + 1;
          const c = (i % 8) + 1;
          return (
            <button
              key={i}
              type="button"
              className={`rev__cell ${canPlay ? 'is-legal' : ''} ${isLast ? 'is-last' : ''}`}
              disabled={!canPlay}
              aria-label={`Row ${r} column ${c}${v === 0 ? ', Tide disc' : v === 1 ? ', Ember disc' : canPlay ? ', legal move' : ''}`}
              onClick={() => onMove({ cell: i })}
            >
              {v !== null && <span className={`rev__disc is-p${v}`} />}
              {v === null && canPlay && <span className="rev__hint" aria-hidden="true" />}
            </button>
          );
        })}
      </div>
    </div>
  );
}

