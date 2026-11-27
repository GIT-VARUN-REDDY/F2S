import type { CSSProperties } from 'react';
import { C4_COLS, C4_ROWS, isOver, type Connect4Move, type Connect4State, type PlayerIdx } from '@twyne/shared';
import { cx } from '../../lib/format';

/**
 * Player 0 is a solid tide disc, player 1 an ember disc with an inner ring, so the two are
 * distinguishable without relying on colour alone.
 */
export function Connect4Board({ state, me, onMove }: { state: Connect4State; me: PlayerIdx; onMove: (m: Connect4Move) => void }) {
  const myTurn = !isOver(state) && state.turn === me;

  return (
    <div className="c4" role="group" aria-label="Connect 4 board">
      {Array.from({ length: C4_COLS }, (_, col) => {
        const full = state.board[col] !== 0; // row 0 is the top
        const playable = myTurn && !full;
        return (
          <button
            key={col}
            type="button"
            className={cx('c4__col', playable && 'is-playable')}
            disabled={!playable}
            aria-label={full ? `Column ${col + 1}, full` : `Drop a disc in column ${col + 1}`}
            onClick={() => onMove({ col })}
          >
            {Array.from({ length: C4_ROWS }, (_, row) => {
              const idx = row * C4_COLS + col;
              const v = state.board[idx]!;
              return (
                <span
                  key={row}
                  className={cx('c4__cell', v === 1 && 'is-p0', v === 2 && 'is-p1', state.lastMove === idx && 'is-last', state.winLine?.includes(idx) && 'is-win')}
                  style={v && state.lastMove === idx ? ({ '--drop': row } as CSSProperties) : undefined}
                />
              );
            })}
          </button>
        );
      })}
    </div>
  );
}
