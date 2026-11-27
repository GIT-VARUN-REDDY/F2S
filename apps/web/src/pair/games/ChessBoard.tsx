import { useEffect, useMemo, useState } from 'react';
import { isOver, type ChessMove, type ChessState, type PlayerIdx } from '@twyne/shared';
import { cx } from '../../lib/format';

type Color = 'w' | 'b';
type PieceType = 'k' | 'q' | 'r' | 'b' | 'n' | 'p';
interface Piece {
  type: PieceType;
  color: Color;
}

/* The solid glyphs read best for both colours; CSS gives white pieces a light fill and a dark outline. */
const GLYPH: Record<PieceType, string> = { k: '♚', q: '♛', r: '♜', b: '♝', n: '♞', p: '♟' };
const NAME: Record<PieceType, string> = { k: 'king', q: 'queen', r: 'rook', b: 'bishop', n: 'knight', p: 'pawn' };
const FILES = ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'] as const;
const PROMOTIONS: Array<{ id: NonNullable<ChessMove['promotion']>; label: string }> = [
  { id: 'q', label: 'Queen' },
  { id: 'r', label: 'Rook' },
  { id: 'b', label: 'Bishop' },
  { id: 'n', label: 'Knight' },
];

function parseFen(fen: string): Map<string, Piece> {
  const out = new Map<string, Piece>();
  fen
    .split(' ')[0]!
    .split('/')
    .forEach((row, r) => {
      let file = 0;
      for (const ch of row) {
        if (/\d/.test(ch)) file += Number(ch);
        else {
          out.set(`${FILES[file]}${8 - r}`, { type: ch.toLowerCase() as PieceType, color: ch === ch.toLowerCase() ? 'b' : 'w' });
          file += 1;
        }
      }
    });
  return out;
}

export function ChessBoard({ state, me, onMove }: { state: ChessState; me: PlayerIdx; onMove: (m: ChessMove) => void }) {
  const myColor: Color = me === 0 ? 'w' : 'b';
  const over = isOver(state);
  const myTurn = !over && state.turn === myColor;
  const pieces = useMemo(() => parseFen(state.fen), [state.fen]);
  const [selected, setSelected] = useState<string | null>(null);
  const [promo, setPromo] = useState<{ from: string; to: string } | null>(null);

  // a new position (either side moved) always clears a half-made selection
  useEffect(() => {
    setSelected(null);
    setPromo(null);
  }, [state.fen]);

  const targets = new Set(selected ? (state.legal[selected] ?? []) : []);
  const kingSquare = state.inCheck ? [...pieces].find(([, p]) => p.type === 'k' && p.color === state.turn)?.[0] : undefined;

  const click = (sq: string) => {
    if (!myTurn) return;
    if (selected && targets.has(sq)) {
      const mover = pieces.get(selected);
      if (mover?.type === 'p' && (sq[1] === '8' || sq[1] === '1')) setPromo({ from: selected, to: sq });
      else onMove({ from: selected, to: sq });
      setSelected(null);
      return;
    }
    setSelected(state.legal[sq]?.length && sq !== selected ? sq : null);
  };

  // the board always puts your own pieces at the bottom
  const ranks = me === 0 ? [8, 7, 6, 5, 4, 3, 2, 1] : [1, 2, 3, 4, 5, 6, 7, 8];
  const files = me === 0 ? FILES : [...FILES].reverse();

  return (
    <div className="chess">
      <div className="chess__board" role="group" aria-label="Chess board">
        {ranks.map((rank, ri) =>
          files.map((file, fi) => {
            const sq = `${file}${rank}`;
            const piece = pieces.get(sq);
            const dark = (FILES.indexOf(file) + rank) % 2 === 1;
            const actionable = myTurn && (targets.has(sq) || !!state.legal[sq]?.length);
            return (
              <button
                key={sq}
                type="button"
                className={cx(
                  'chess__sq',
                  dark ? 'is-dark' : 'is-light',
                  selected === sq && 'is-selected',
                  targets.has(sq) && (piece ? 'is-capture' : 'is-target'),
                  (state.lastMove?.from === sq || state.lastMove?.to === sq) && 'is-last',
                  kingSquare === sq && 'is-check',
                )}
                aria-label={piece ? `${sq}, ${piece.color === 'w' ? 'white' : 'black'} ${NAME[piece.type]}` : `${sq}, empty`}
                aria-disabled={!actionable}
                tabIndex={actionable ? 0 : -1}
                onClick={() => click(sq)}
              >
                {fi === 0 ? <span className="chess__rank" aria-hidden="true">{rank}</span> : null}
                {ri === 7 ? <span className="chess__file" aria-hidden="true">{file}</span> : null}
                {piece ? (
                  <span className={cx('chess__piece', piece.color === 'w' ? 'is-white' : 'is-black')} aria-hidden="true">
                    {GLYPH[piece.type]}
                    {'︎'}
                  </span>
                ) : null}
              </button>
            );
          }),
        )}

        {promo ? (
          <div className="chess__promo glass glass--solid glass--md" role="dialog" aria-label="Promote your pawn">
            <p>Promote to</p>
            <div className="row row--wrap">
              {PROMOTIONS.map((p) => (
                <button
                  key={p.id}
                  type="button"
                  className="chess__promo-btn"
                  aria-label={p.label}
                  onClick={() => {
                    onMove({ ...promo, promotion: p.id });
                    setPromo(null);
                  }}
                >
                  <span className={cx('chess__piece', me === 0 ? 'is-white' : 'is-black')} aria-hidden="true">
                    {GLYPH[p.id]}
                    {'︎'}
                  </span>
                </button>
              ))}
            </div>
          </div>
        ) : null}
      </div>

      <ol className="chess__moves" aria-label="Moves so far">
        {Array.from({ length: Math.ceil(state.moves.length / 2) }, (_, i) => (
          <li key={i}>
            <span className="chess__num">{i + 1}.</span>
            <span>{state.moves[i * 2]}</span>
            <span>{state.moves[i * 2 + 1] ?? ''}</span>
          </li>
        ))}
        {state.moves.length === 0 ? <li className="chess__none">White moves first.</li> : null}
      </ol>
    </div>
  );
}
