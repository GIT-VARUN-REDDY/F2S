import {
  BS_SIZE,
  isOver,
  type BattleshipMove,
  type BattleshipState,
  type PlayerIdx,
} from '@f2s/shared';

interface Props {
  state: BattleshipState;
  me: PlayerIdx;
  onMove: (move: BattleshipMove) => void;
}

const COLS = ['A', 'B', 'C', 'D', 'E', 'F', 'G'];

export function BattleshipBoard({ state, me, onMove }: Props) {
  const over = isOver(state);
  const myTurn = state.turn === me && !over;
  const opp: PlayerIdx = me === 0 ? 1 : 0;

  const myBoard = state.boards[me];
  const oppBoard = state.boards[opp];

  const myShipCells = new Set(myBoard.ships.flatMap((s) => s.cells));
  const myHits = new Set(myBoard.hits);
  const myIncoming = new Set(myBoard.shots);

  const oppShots = new Set(oppBoard.shots);
  const oppHits = new Set(oppBoard.hits);
  const oppRevealedShipCells = new Set(oppBoard.ships.flatMap((s) => s.cells));

  const statusText = state.lastShot
    ? `${state.lastShot.by === me ? 'Your shot' : 'Incoming'} at ${COLS[state.lastShot.cell % BS_SIZE]}${Math.floor(state.lastShot.cell / BS_SIZE) + 1}: ${
        state.lastShot.result === 'sunk'
          ? `Sunk ${state.lastShot.shipName}!`
          : state.lastShot.result === 'hit'
            ? 'Direct hit!'
            : 'Splash'
      }`
    : myTurn
      ? 'Pick a coordinate to fire a salvo'
      : 'Waiting for partner salvo';

  return (
    <div className="bs">
      <div className={`bs__banner ${state.lastShot?.result === 'sunk' ? 'is-sunk' : state.lastShot?.result === 'hit' ? 'is-hit' : ''}`}>
        {statusText}
      </div>

      <div className="bs__grids">
        <section className="bs__panel">
          <header className="bs__panel-head">
            <strong>Enemy Waters</strong>
            <span className="bs__fleet">
              {oppBoard.ships.map((s) => (
                <span key={s.id} className={`bs__ship-tag ${s.sunk ? 'is-sunk' : ''}`}>
                  {s.name} ({s.length})
                </span>
              ))}
            </span>
          </header>

          <div className="bs__grid is-target" role="grid" aria-label="Enemy waters target grid">
            {Array.from({ length: BS_SIZE * BS_SIZE }, (_, idx) => {
              const r = Math.floor(idx / BS_SIZE);
              const c = idx % BS_SIZE;
              const shot = oppShots.has(idx);
              const hit = oppHits.has(idx);
              const revealed = oppRevealedShipCells.has(idx);
              const canFire = myTurn && !shot;
              const isLast = state.lastShot?.by === me && state.lastShot.cell === idx;

              return (
                <button
                  key={idx}
                  type="button"
                  disabled={!canFire}
                  className={[
                    'bs__cell',
                    hit ? 'is-hit' : shot ? 'is-miss' : '',
                    revealed && !hit ? 'is-revealed' : '',
                    canFire ? 'is-aimable' : '',
                    isLast ? 'is-last' : '',
                  ].join(' ')}
                  aria-label={`Target ${COLS[c]}${r + 1}${hit ? ', hit' : shot ? ', miss' : ''}`}
                  onClick={() => onMove({ cell: idx })}
                >
                  {hit ? '✕' : shot ? '•' : ''}
                </button>
              );
            })}
          </div>
        </section>

        <section className="bs__panel is-own">
          <header className="bs__panel-head">
            <strong>Your Fleet</strong>
            <span className="bs__fleet">
              {myBoard.ships.map((s) => (
                <span key={s.id} className={`bs__ship-tag ${s.sunk ? 'is-sunk' : ''}`}>
                  {s.name}
                </span>
              ))}
            </span>
          </header>

          <div className="bs__grid is-home" role="grid" aria-label="Your fleet grid">
            {Array.from({ length: BS_SIZE * BS_SIZE }, (_, idx) => {
              const hasShip = myShipCells.has(idx);
              const hit = myHits.has(idx);
              const splash = myIncoming.has(idx) && !hit;
              const isLast = state.lastShot?.by === opp && state.lastShot.cell === idx;

              return (
                <div
                  key={idx}
                  className={[
                    'bs__cell',
                    hasShip ? 'is-ship' : '',
                    hit ? 'is-hit' : splash ? 'is-miss' : '',
                    isLast ? 'is-last' : '',
                  ].join(' ')}
                >
                  {hit ? '✕' : splash ? '•' : ''}
                </div>
              );
            })}
          </div>
        </section>
      </div>
    </div>
  );
}

