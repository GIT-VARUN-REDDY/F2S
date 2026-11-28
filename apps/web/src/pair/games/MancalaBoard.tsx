import { P0_STORE, P1_STORE, isOver, type MancalaMove, type MancalaState, type PlayerIdx } from '@f2s/shared';

interface Props {
  state: MancalaState;
  me: PlayerIdx;
  onMove: (move: MancalaMove) => void;
}

function Pebbles({ count }: { count: number }) {
  const visible = Math.min(count, 12);
  return (
    <span className="mnc__pebbles" aria-hidden="true">
      {Array.from({ length: visible }, (_, k) => (
        <span key={k} className="mnc__stone" />
      ))}
    </span>
  );
}

export function MancalaBoard({ state, me, onMove }: Props) {
  const over = isOver(state);
  const myTurn = state.turn === me && !over;

  // Counter-clockwise flow: your store on the right, your pits along the bottom left-to-right,
  // opponent's pits along the top right-to-left toward opponent's store on the left.
  const bottomPits = me === 0 ? [0, 1, 2, 3, 4, 5] : [7, 8, 9, 10, 11, 12];
  const topPits = me === 0 ? [12, 11, 10, 9, 8, 7] : [5, 4, 3, 2, 1, 0];
  const myStore = me === 0 ? P0_STORE : P1_STORE;
  const oppStore = me === 0 ? P1_STORE : P0_STORE;
  const oppIdx: PlayerIdx = me === 0 ? 1 : 0;

  const banner =
    state.lastEvent === 'extra' && !over
      ? state.turn === me
        ? 'Extra turn! Landed in your store'
        : 'Partner gets an extra turn'
      : state.lastEvent === 'capture'
        ? 'Captured opposite pot!'
        : myTurn
          ? 'Choose one of your bottom pits'
          : 'Waiting for partner to sow';

  return (
    <div className="mnc">
      <div className="mnc__hint">{banner}</div>

      <div className="mnc__tray" role="group" aria-label="Mancala board">
        <div className={`mnc__store is-p${oppIdx}`} aria-label={`Partner store: ${state.pits[oppStore]} stones`}>
          <span className="mnc__store-label">Partner</span>
          <span className="mnc__count">{state.pits[oppStore]}</span>
          <Pebbles count={state.pits[oppStore]!} />
        </div>

        <div className="mnc__rows">
          <div className="mnc__row is-top">
            {topPits.map((idx) => (
              <div
                key={idx}
                className={`mnc__pit is-opp ${state.lastPit === idx ? 'is-last' : ''}`}
                aria-label={`Partner pit, ${state.pits[idx]} stones`}
              >
                <span className="mnc__count">{state.pits[idx]}</span>
                <Pebbles count={state.pits[idx]!} />
              </div>
            ))}
          </div>

          <div className="mnc__row is-bottom">
            {bottomPits.map((idx) => {
              const stones = state.pits[idx]!;
              const canPlay = myTurn && stones > 0;
              return (
                <button
                  key={idx}
                  type="button"
                  disabled={!canPlay}
                  className={`mnc__pit is-mine ${canPlay ? 'is-playable' : ''} ${state.lastPit === idx ? 'is-last' : ''}`}
                  aria-label={`Your pit ${idx - bottomPits[0]! + 1}, ${stones} stones`}
                  onClick={() => onMove({ pit: idx })}
                >
                  <span className="mnc__count">{stones}</span>
                  <Pebbles count={stones} />
                </button>
              );
            })}
          </div>
        </div>

        <div className={`mnc__store is-p${me}`} aria-label={`Your store: ${state.pits[myStore]} stones`}>
          <span className="mnc__store-label">Yours</span>
          <span className="mnc__count">{state.pits[myStore]}</span>
          <Pebbles count={state.pits[myStore]!} />
        </div>
      </div>
    </div>
  );
}

