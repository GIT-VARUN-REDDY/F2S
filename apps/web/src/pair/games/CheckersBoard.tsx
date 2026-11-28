import { useEffect, useMemo, useState } from 'react';
import {
  checkersLegalMoves,
  isOver,
  type CheckersMove,
  type CheckersState,
  type PlayerIdx,
} from '@f2s/shared';

interface Props {
  state: CheckersState;
  me: PlayerIdx;
  onMove: (move: CheckersMove) => void;
}

export function CheckersBoard({ state, me, onMove }: Props) {
  const over = isOver(state);
  const myTurn = state.turn === me && !over;
  const legal = useMemo(() => (myTurn ? checkersLegalMoves(state) : []), [myTurn, state]);

  const [selected, setSelected] = useState<number | null>(state.chainAt);

  useEffect(() => {
    if (state.chainAt !== null) {
      setSelected(state.chainAt);
      return;
    }
    setSelected(null);
  }, [state.chainAt, state.turn, state.lastMove]);

  const activeFrom = state.chainAt ?? selected;
  const selectableFrom = useMemo(() => new Set(legal.map((m) => m.from)), [legal]);
  const targetsForSelected = useMemo(
    () => new Set(activeFrom === null ? [] : legal.filter((m) => m.from === activeFrom).map((m) => m.to)),
    [activeFrom, legal],
  );
  const mustCapture = myTurn && legal.some((m) => Math.abs(Math.floor(m.to / 8) - Math.floor(m.from / 8)) === 2);

  // Orient the board so `me` always plays upward from the bottom.
  const indices = useMemo(() => {
    const out: number[] = [];
    for (let vr = 0; vr < 8; vr++) {
      for (let vc = 0; vc < 8; vc++) {
        const r = me === 1 ? 7 - vr : vr;
        const c = me === 1 ? 7 - vc : vc;
        out.push(r * 8 + c);
      }
    }
    return out;
  }, [me]);

  const clickSquare = (idx: number) => {
    if (!myTurn) return;
    if (targetsForSelected.has(idx) && activeFrom !== null) {
      onMove({ from: activeFrom, to: idx });
      return;
    }
    if (state.chainAt !== null) return;
    if (selectableFrom.has(idx)) {
      setSelected((cur) => (cur === idx ? null : idx));
    } else {
      setSelected(null);
    }
  };

  return (
    <div className="chk">
      <div className="chk__meta">
        <span>
          {mustCapture
            ? state.chainAt !== null
              ? 'Multi-jump! Finish your capture chain'
              : 'Jump available — capture is forced'
            : myTurn
              ? 'Select a piece to advance diagonally'
              : 'Waiting for opponent move'}
        </span>
      </div>

      <div className="chk__board" role="grid" aria-label="Checkers board">
        {indices.map((idx) => {
          const r = Math.floor(idx / 8);
          const c = idx % 8;
          const dark = (r + c) % 2 === 1;
          const piece = state.board[idx];
          const isSel = activeFrom === idx;
          const isTarget = targetsForSelected.has(idx);
          const isFromHint = myTurn && selectableFrom.has(idx) && activeFrom === null;
          const isLast = state.lastMove !== null && (state.lastMove[0] === idx || state.lastMove[1] === idx);

          return (
            <button
              key={idx}
              type="button"
              disabled={!dark || (!myTurn && !piece)}
              className={[
                'chk__cell',
                dark ? 'is-dark' : 'is-light',
                isSel ? 'is-selected' : '',
                isTarget ? 'is-target' : '',
                isFromHint ? 'is-movable' : '',
                isLast ? 'is-last' : '',
              ].join(' ')}
              aria-label={`Row ${r + 1} column ${c + 1}${piece ? `, ${piece.p === 0 ? 'Tide' : 'Ember'}${piece.k ? ' king' : ''}` : ''}`}
              onClick={() => clickSquare(idx)}
            >
              {piece && (
                <span className={`chk__piece is-p${piece.p} ${piece.k ? 'is-king' : ''}`}>
                  {piece.k && <span className="chk__crown" aria-hidden="true">♛</span>}
                </span>
              )}
              {isTarget && !piece && <span className="chk__dot" aria-hidden="true" />}
            </button>
          );
        })}
      </div>
    </div>
  );
}

