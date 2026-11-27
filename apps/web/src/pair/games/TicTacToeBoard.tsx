import { isOver, type PlayerIdx, type TicTacToeMove, type TicTacToeState } from '@twyne/shared';
import { cx } from '../../lib/format';

/** X is player 0 (tide), O is player 1 (ember). The strokes draw themselves when a mark lands. */
function Mark({ kind }: { kind: 1 | 2 }) {
  return kind === 1 ? (
    <svg viewBox="0 0 48 48" className="ttt__mark ttt__mark--x" aria-hidden="true">
      <path d="M12 12 36 36" pathLength="1" />
      <path d="M36 12 12 36" pathLength="1" />
    </svg>
  ) : (
    <svg viewBox="0 0 48 48" className="ttt__mark ttt__mark--o" aria-hidden="true">
      <circle cx="24" cy="24" r="13" pathLength="1" />
    </svg>
  );
}

const label = (cell: number, v: 0 | 1 | 2) =>
  `Row ${Math.floor(cell / 3) + 1}, column ${(cell % 3) + 1}, ${v === 0 ? 'empty' : v === 1 ? 'X' : 'O'}`;

export function TicTacToeBoard({ state, me, onMove }: { state: TicTacToeState; me: PlayerIdx; onMove: (m: TicTacToeMove) => void }) {
  const myTurn = !isOver(state) && state.turn === me;
  return (
    <div className="ttt" role="group" aria-label="Tic-tac-toe board">
      {state.board.map((v, i) => {
        const playable = myTurn && v === 0;
        return (
          <button
            key={i}
            type="button"
            className={cx('ttt__cell', state.winLine?.includes(i) && 'is-win', state.lastMove === i && 'is-last', playable && 'is-playable')}
            aria-label={label(i, v)}
            disabled={!playable}
            onClick={() => onMove({ cell: i })}
          >
            {v ? <Mark kind={v} /> : playable ? <span className="ttt__ghost">{me === 0 ? 'X' : 'O'}</span> : null}
          </button>
        );
      })}
    </div>
  );
}
