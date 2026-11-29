import { useCallback, useEffect, useState } from 'react';
import { GAME_META, GAME_TYPES, isOver, type GameInviteDTO, type GameSnapshot, type GameType, type PlayerIdx } from '@f2s/shared';
import { cx } from '../lib/format';
import { ask } from '../lib/socket';
import { useAuth } from '../state/auth';
import { useLive } from '../state/live';
import { useToast } from '../state/toast';
import { Button, Modal, Spinner } from '../ui/kit';
import { Icon } from '../ui/icons';
import { BattleshipBoard } from './games/BattleshipBoard';
import { CheckersBoard } from './games/CheckersBoard';
import { Connect4Board } from './games/Connect4Board';
import { ChessBoard } from './games/ChessBoard';
import { DotsBoard } from './games/DotsBoard';
import { MancalaBoard } from './games/MancalaBoard';
import { PongBoard } from './games/PongBoard';
import { ReversiBoard } from './games/ReversiBoard';
import { TicTacToeBoard } from './games/TicTacToeBoard';

type Tone = 'turn' | 'wait' | 'win' | 'lose' | 'draw';

const CHESS_DRAW: Record<string, string> = {
  stalemate: 'Draw by stalemate',
  insufficient: 'Draw: not enough pieces to win',
  repetition: 'Draw by repetition',
  fifty: 'Draw by the fifty-move rule',
};

function describe(s: GameSnapshot, me: PlayerIdx, partner: string): { text: string; tone: Tone } {
  if (s.status === 'over' || isOver(s.state)) {
    const w = s.state.winner;
    if (w !== null) {
      const text = s.type === 'chess' && s.state.reason === 'checkmate' ? (w === me ? 'Checkmate. You won' : `Checkmate. ${partner} won`) : w === me ? 'You won' : `${partner} won`;
      return { text, tone: w === me ? 'win' : 'lose' };
    }
    return { text: s.type === 'chess' ? (CHESS_DRAW[s.state.reason ?? ''] ?? "It's a draw") : "It's a draw", tone: 'draw' };
  }
  switch (s.type) {
    case 'tictactoe':
    case 'connect4':
    case 'reversi':
    case 'checkers':
    case 'dots':
    case 'mancala':
    case 'battleship':
      return s.state.turn === me ? { text: 'Your turn', tone: 'turn' } : { text: `${partner}'s turn`, tone: 'wait' };
    case 'chess': {
      const mine = (s.state.turn === 'w' ? 0 : 1) === me;
      const text = mine ? 'Your move' : `${partner}'s move`;
      return { text: s.state.inCheck ? `${text}. Check` : text, tone: mine ? 'turn' : 'wait' };
    }
    case 'pong':
      return s.state.phase === 'countdown' ? { text: 'Get ready', tone: 'turn' } : { text: 'Rally!', tone: 'turn' };
  }
}

const SIDES: Record<GameType, [string, string]> = {
  tictactoe: ['X', 'O'],
  connect4: ['Tide discs', 'Ember discs'],
  chess: ['White', 'Black'],
  pong: ['Left paddle', 'Right paddle'],
  reversi: ['Tide discs', 'Ember discs'],
  checkers: ['Tide pieces', 'Ember pieces'],
  dots: ['◆ Tide', '● Ember'],
  mancala: ['Bottom row', 'Top row'],
  battleship: ['Admiral 1', 'Admiral 2'],
};

/* ------------------------------------------------------------------ */

function GameBoard({
  snapshot,
  me,
  names,
  onMove,
  onPong,
}: {
  snapshot: GameSnapshot;
  me: PlayerIdx;
  names: [string, string];
  onMove: (move: unknown) => void;
  onPong: (dir: -1 | 0 | 1) => void;
}) {
  switch (snapshot.type) {
    case 'tictactoe':
      return <TicTacToeBoard state={snapshot.state} me={me} onMove={onMove} />;
    case 'connect4':
      return <Connect4Board state={snapshot.state} me={me} onMove={onMove} />;
    case 'chess':
      return <ChessBoard state={snapshot.state} me={me} onMove={onMove} />;
    case 'pong':
      return <PongBoard state={snapshot.state} me={me} names={names} onInput={onPong} />;
    case 'reversi':
      return <ReversiBoard state={snapshot.state} me={me} onMove={onMove} />;
    case 'checkers':
      return <CheckersBoard state={snapshot.state} me={me} onMove={onMove} />;
    case 'dots':
      return <DotsBoard state={snapshot.state} me={me} onMove={onMove} />;
    case 'mancala':
      return <MancalaBoard state={snapshot.state} me={me} onMove={onMove} />;
    case 'battleship':
      return <BattleshipBoard state={snapshot.state} me={me} onMove={onMove} />;
  }
}

export function GamesHub() {
  const { socket, pair } = useLive();
  const { user } = useAuth();
  const toast = useToast();
  const [session, setSession] = useState<GameSnapshot | null>(null);
  const [invite, setInvite] = useState<GameInviteDTO | null>(null);
  const [loaded, setLoaded] = useState(false);
  const [busy, setBusy] = useState<string | null>(null);
  const [confirmQuit, setConfirmQuit] = useState(false);

  const partner = pair?.partner.name ?? 'Your pair';
  const meId = user?.id;

  useEffect(() => {
    if (!socket) return;
    const sync = () =>
      ask<{ session: GameSnapshot | null; invite: GameInviteDTO | null }>(socket, 'game:sync')
        .then((r) => {
          setSession(r.session);
          setInvite(r.invite);
        })
        .catch(() => undefined)
        .finally(() => setLoaded(true));
    void sync();
    const onState = (g: GameSnapshot) => {
      setSession(g);
      setInvite(null);
    };
    const onClosed = () => setSession(null);
    const onInvite = (i: GameInviteDTO) => setInvite(i);
    const onResolved = () => setInvite(null);
    socket.on('connect', sync);
    socket.on('game:state', onState);
    socket.on('game:closed', onClosed);
    socket.on('game:invite', onInvite);
    socket.on('game:invite:resolved', onResolved);
    return () => {
      socket.off('connect', sync);
      socket.off('game:state', onState);
      socket.off('game:closed', onClosed);
      socket.off('game:invite', onInvite);
      socket.off('game:invite:resolved', onResolved);
    };
  }, [socket]);

  const run = useCallback(
    async (key: string, fn: () => Promise<unknown>) => {
      setBusy(key);
      try {
        await fn();
      } catch (err) {
        toast.error((err as Error).message);
      } finally {
        setBusy(null);
      }
    },
    [toast],
  );

  const sendInvite = (game: GameType) => {
    if (!pair?.partner.online) {
      toast.show(`${partner} is not online right now.`);
      return;
    }
    if (!socket?.connected) {
      toast.error('Real-time server is not connected. Set VITE_API_URL to your WebSocket API host.');
      return;
    }
    const optimistic: GameInviteDTO = { game, by: meId!, at: Date.now() };
    setInvite(optimistic);
    return run(game, async () => {
      try {
        await ask(socket, 'game:invite', { game });
      } catch (err) {
        setInvite((cur) => (cur === optimistic ? null : cur));
        throw err;
      }
    });
  };
  const respond = (accept: boolean) => {
    const prev = invite;
    if (!accept) setInvite(null);
    return run(accept ? 'accept' : 'decline', async () => {
      try {
        await ask(socket!, 'game:respond', { accept });
      } catch (err) {
        if (!accept && prev) setInvite(prev);
        throw err;
      }
    });
  };
  const rematch = () => run('rematch', () => ask(socket!, 'game:rematch'));
  const move = useCallback(
    (m: unknown) => {
      if (socket) ask(socket, 'game:move', { move: m }).catch((err: Error) => toast.error(err.message));
    },
    [socket, toast],
  );
  const pong = useCallback((dir: -1 | 0 | 1) => socket?.emit('pong:input', { dir }), [socket]);
  const quit = () => {
    socket?.emit('game:quit');
    setSession(null);
    setConfirmQuit(false);
  };

  if (!loaded) {
    return (
      <div className="panel-loading">
        <Spinner label="Loading games" />
      </div>
    );
  }

  /* ---- a game is running (or just finished) ---- */
  if (session) {
    const me = Math.max(0, session.players.indexOf(meId ?? '')) as PlayerIdx;
    const names: [string, string] = me === 0 ? ['You', partner] : [partner, 'You'];
    const meta = GAME_META[session.type];
    const status = describe(session, me, partner);
    const over = session.status === 'over' || isOver(session.state);

    return (
      <section className={cx('stage glass glass--xl', `stage--${session.type}`)} aria-label={`${meta.label} with ${partner}`}>
        <header className="stage__head">
          <div className="stage__title">
            <span aria-hidden="true">{meta.emoji}</span>
            <h2>{meta.label}</h2>
          </div>
          <div className="stage__players">
            {([0, 1] as const).map((i) => (
              <span key={i} className={cx('seat', `seat--p${i}`, me === i && 'is-me', !over && isTurn(session, i) && 'is-turn')}>
                <i aria-hidden="true" />
                <b>{names[i]}</b>
                <small>{SIDES[session.type][i]}</small>
              </span>
            ))}
          </div>
        </header>

        <p className={cx('stage__status', `is-${status.tone}`)} role="status" aria-live="polite">
          {over ? <Icon name="trophy" /> : null}
          {status.text}
        </p>

        <div className="stage__board">
          <GameBoard key={`${session.type}-${session.round}`} snapshot={session} me={me} names={names} onMove={move} onPong={pong} />
        </div>

        <footer className="stage__foot">
          {over ? (
            <>
              <Button variant="primary" icon="refresh" loading={busy === 'rematch'} onClick={() => void rematch()}>
                Rematch
              </Button>
              <Button variant="glass" onClick={quit}>
                Back to games
              </Button>
              <span className="stage__note">Rematch swaps sides.</span>
            </>
          ) : (
            <Button variant="ghost" icon="x" onClick={() => setConfirmQuit(true)}>
              End game
            </Button>
          )}
        </footer>

        <Modal
          open={confirmQuit}
          onClose={() => setConfirmQuit(false)}
          title="End this game?"
          description={`This closes the game for you and ${partner}.`}
          actions={
            <>
              <Button variant="ghost" onClick={() => setConfirmQuit(false)}>
                Keep playing
              </Button>
              <Button variant="danger" onClick={quit}>
                End game
              </Button>
            </>
          }
        />
      </section>
    );
  }

  /* ---- picker ---- */
  const incoming = invite && invite.by !== meId ? invite : null;
  const outgoing = invite && invite.by === meId ? invite : null;

  return (
    <div className="games">
      {incoming ? (
        <div className="notice glass glass--md" role="alert">
          <span className="notice__emoji" aria-hidden="true">
            {GAME_META[incoming.game].emoji}
          </span>
          <p className="grow">
            <b>{partner}</b> invited you to play {GAME_META[incoming.game].label}.
          </p>
          <Button variant="primary" size="sm" loading={busy === 'accept'} onClick={() => void respond(true)}>
            Play
          </Button>
          <Button variant="ghost" size="sm" disabled={busy === 'accept'} onClick={() => void respond(false)}>
            Not now
          </Button>
        </div>
      ) : null}

      {outgoing ? (
        <div className="notice glass glass--md" role="status">
          <span className="notice__emoji" aria-hidden="true">
            {GAME_META[outgoing.game].emoji}
          </span>
          <p className="grow">
            Waiting for <b>{partner}</b> to accept {GAME_META[outgoing.game].label}…
          </p>
          <Button variant="ghost" size="sm" loading={busy === 'decline'} onClick={() => void respond(false)}>
            Cancel invite
          </Button>
        </div>
      ) : null}

      <ul className="games__grid">
        {GAME_TYPES.map((g) => {
          const meta = GAME_META[g];
          return (
            <li key={g} className={cx('gamecard glass', `gamecard--${meta.accent}`)}>
              <div className="gamecard__art" aria-hidden="true">
                <img
                  className="img-fade"
                  src={`/images/games/${g}.jpg`}
                  alt=""
                  decoding="async"
                  ref={(el) => {
                    if (el?.complete) el.classList.add('is-loaded');
                  }}
                  onLoad={(e) => e.currentTarget.classList.add('is-loaded')}
                />
              </div>
              <h3>{meta.label}</h3>
              <p>{meta.blurb}</p>
              <Button variant="primary" block loading={busy === g} disabled={!!invite} onClick={() => void sendInvite(g)}>
                Invite {partner.split(' ')[0]}
              </Button>
            </li>
          );
        })}
      </ul>
      <p className="games__note">Your pair gets an invite in chat and a notification. Stats are saved to your Pair Space.</p>
    </div>
  );
}

function isTurn(s: GameSnapshot, idx: number): boolean {
  switch (s.type) {
    case 'tictactoe':
    case 'connect4':
    case 'reversi':
    case 'checkers':
    case 'dots':
    case 'mancala':
    case 'battleship':
      return s.state.turn === idx;
    case 'chess':
      return (s.state.turn === 'w' ? 0 : 1) === idx;
    case 'pong':
      return false;
  }
}
