import { useEffect, useState } from 'react';
import { EMOJI_BURSTS, MOODS } from '@f2s/shared';
import { endpoints } from '../lib/api';
import { cx, daysTogether, plural } from '../lib/format';
import { Link, navigate, useSearchParams } from '../lib/router';
import { useSeo } from '../lib/seo';
import { useAuth } from '../state/auth';
import { useLive } from '../state/live';
import { useToast } from '../state/toast';
import { ReportDialog } from '../components/ReportDialog';
import { Avatar, Button, Empty, IconButton, Menu, MenuItem, MenuSep, Modal, Tabs, Verified } from '../ui/kit';
import { Icon, type IconName } from '../ui/icons';
import { GamesHub } from '../pair/GamesHub';
import { WatchTogether } from '../pair/WatchTogether';
import { Whiteboard } from '../pair/Whiteboard';

type Tab = 'games' | 'draw' | 'watch';

const TABS: Array<{ id: Tab; label: string; icon: IconName }> = [
  { id: 'games', label: 'Games', icon: 'gamepad' },
  { id: 'draw', label: 'Draw', icon: 'pencil' },
  { id: 'watch', label: 'Watch', icon: 'play' },
];

const isTab = (v: string | null): v is Tab => TABS.some((t) => t.id === v);

function streakText(holder: 'me' | 'partner' | null, count: number, partner: string) {
  if (!holder || count < 2) return 'No streak yet';
  return holder === 'me' ? `You're on a ${count}-win streak` : `${partner} is on a ${count}-win streak`;
}

export default function PairSpace() {
  useSeo({ title: 'Pair Space', noindex: true });
  const { user } = useAuth();
  const { pair, ready, connected, incoming, outgoing, sendBurst, setBellOpen, setChatOpen, endPair, refreshPair } = useLive();

  useEffect(() => {
    void refreshPair();
  }, [refreshPair]);
  const toast = useToast();
  const params = useSearchParams();
  const [confirm, setConfirm] = useState<'unpair' | 'block' | null>(null);
  const [report, setReport] = useState(false);
  const [busy, setBusy] = useState(false);
  const [fullscreen, setFullscreen] = useState(false);

  useEffect(() => {
    const sync = () => setFullscreen(Boolean(document.fullscreenElement));
    document.addEventListener('fullscreenchange', sync);
    sync();
    return () => document.removeEventListener('fullscreenchange', sync);
  }, []);

  const toggleFullscreen = async () => {
    try {
      if (document.fullscreenElement) await document.exitFullscreen();
      else await document.documentElement.requestFullscreen();
    } catch {
      toast.error('Fullscreen is unavailable on this device.');
    }
  };

  const requested = params.get('tab');
  const tab: Tab = isTab(requested) ? requested : 'games';
  const setTab = (t: Tab) => navigate(`/pair?tab=${t}`, { replace: true });

  /* ---------- not paired ---------- */
  if (!pair) {
    if (!ready) {
      return (
        <div className="page container ps">
          <div className="ps__head glass glass--xl skeleton" style={{ height: 150 }} aria-hidden="true" />
        </div>
      );
    }
    return (
      <div className="page container ps">
        <div className="glass glass--xl ps__locked">
          <img
            className="ps__locked-img img-fade"
            src="/images/pair-space.jpg"
            alt=""
            decoding="async"
            ref={(el) => {
              if (el?.complete) el.classList.add('is-loaded');
            }}
            onLoad={(e) => e.currentTarget.classList.add('is-loaded')}
          />
          <Empty
            title="Your Pair Space opens when you're paired"
            action={
              <div className="row row--wrap" style={{ justifyContent: 'center', marginTop: 'var(--sp-3)' }}>
                <Link to="/discover" className="btn btn--primary btn--lg">
                  Find your pair
                </Link>
                {incoming.length > 0 ? (
                  <Button size="lg" onClick={() => setBellOpen(true)}>
                    {plural(incoming.length, 'request')} waiting
                  </Button>
                ) : null}
              </div>
            }
          >
            Games, a drawing board, watch parties and a private chat unlock the moment someone accepts your request.
            {outgoing.length > 0 ? ` You have ${plural(outgoing.length, 'request')} out right now.` : ''}
          </Empty>
          <ul className="ps__perks" aria-label="What's inside">
            {[
              ['🎮', 'Two-player games'],
              ['✏️', 'A drawing board'],
              ['🍿', 'Watch together'],
              ['💬', 'Chat and calls'],
            ].map(([emoji, label]) => (
              <li key={label} className="chip chip--static">
                <span aria-hidden="true">{emoji}</span> {label}
              </li>
            ))}
          </ul>
        </div>
      </div>
    );
  }

  /* ---------- paired ---------- */
  const partner = pair.partner;
  const first = partner.name.split(' ')[0]!;
  const mood = MOODS.find((m) => m.id === partner.mood);
  const { stats } = pair;

  const leave = async (alsoBlock: boolean) => {
    setBusy(true);
    try {
      if (alsoBlock) await endpoints.block(partner.id); // the server ends the pair as part of blocking
      await endPair();
      toast.success(alsoBlock ? `${partner.name} is blocked and your pair has ended.` : 'Your pair has ended.');
      setConfirm(null);
      navigate('/discover');
    } catch (err) {
      toast.error((err as Error).message);
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="page container ps">
      <header className={cx('ps__head glass glass--xl', tab !== 'games' && 'is-compact')}>
        <div className="ps__who">
          <div className="ps__avatars" aria-hidden="true">
            <Avatar name={user!.name} photo={user!.photos[0]} size={tab === 'games' ? 60 : 44} />
            <span className="ps__knot">
              <Icon name="link" />
            </span>
            <Avatar name={partner.name} photo={partner.photo} size={tab === 'games' ? 60 : 44} online={partner.online} />
          </div>
          <div className="grow">
            <h1 className="ps__title">
              You &amp; {partner.name}
              {partner.verified ? <Verified /> : null}
            </h1>
            <p className="ps__sub">
              <span className={cx('ps__status', partner.online && 'is-online')}>{partner.online ? `${first} is online` : `${first} is offline`}</span>
              {mood ? (
                <span className="chip chip--static">
                  <span aria-hidden="true">{mood.emoji}</span> {mood.label}
                </span>
              ) : null}
              <span className="text-muted">Day {daysTogether(pair.createdAt)} together</span>
            </p>
          </div>
        </div>

        <dl className="ps__stats">
          <div>
            <dt>Games played</dt>
            <dd>{stats.games}</dd>
          </div>
          <div>
            <dt>Wins</dt>
            <dd>
              <b>{stats.myWins}</b>
              <span aria-hidden="true"> – </span>
              <span className="sr-only"> to </span>
              {stats.partnerWins}
            </dd>
          </div>
          <div>
            <dt>Streak</dt>
            <dd className="ps__streak">{streakText(stats.streak.holder, stats.streak.count, first)}</dd>
          </div>
        </dl>

        <div className="ps__actions">
          <div className="bursts-bar" role="group" aria-label={`Send ${first} a reaction`}>
            {EMOJI_BURSTS.map((e) => (
              <button key={e} type="button" className="emojibtn" aria-label={`Send ${e}`} onClick={() => sendBurst(e)} disabled={!connected}>
                {e}
              </button>
            ))}
          </div>
          <div className="row">
            <Button icon="chat" variant="primary" className="ps__chat" onClick={() => setChatOpen(true)}>
              {daysTogether(pair.createdAt) <= 1 && stats.games === 0 ? 'Say hi' : 'Open chat'}
            </Button>
            <Menu
              label="Pair options"
              trigger={({ toggle, props }) => <IconButton icon="more" label="Pair options" tone="glass" onClick={toggle} {...props} />}
            >
              <MenuItem icon="flag" onClick={() => setReport(true)}>
                Report {first}
              </MenuItem>
              <MenuItem icon="ban" danger onClick={() => setConfirm('block')}>
                Block {first}
              </MenuItem>
              <MenuSep />
              <MenuItem icon="unlink" danger onClick={() => setConfirm('unpair')}>
                End this pair
              </MenuItem>
            </Menu>
          </div>
        </div>
      </header>

      <div className="ps__nav">
        <Tabs value={tab} onChange={setTab} items={TABS} label="Pair Space" />
        {document.fullscreenEnabled ? (
          <IconButton
            icon={fullscreen ? 'minimize' : 'expand'}
            label={fullscreen ? 'Exit fullscreen' : 'Enter fullscreen'}
            tone="glass"
            onClick={() => void toggleFullscreen()}
          />
        ) : null}
      </div>

      <div key={tab} className="ps__panel" role="tabpanel" id={`panel-${tab}`} aria-labelledby={`tab-${tab}`}>
        {tab === 'games' ? <GamesHub /> : null}
        {tab === 'draw' ? <Whiteboard /> : null}
        {tab === 'watch' ? <WatchTogether /> : null}
      </div>

      <Modal
        open={confirm === 'unpair'}
        onClose={() => setConfirm(null)}
        title={`End your pair with ${partner.name}?`}
        description="Your Pair Space and chat close for both of you. You can find someone new right away."
        actions={
          <>
            <Button variant="ghost" onClick={() => setConfirm(null)}>
              Stay paired
            </Button>
            <Button variant="danger" loading={busy} onClick={() => void leave(false)}>
              End pair
            </Button>
          </>
        }
      />
      <Modal
        open={confirm === 'block'}
        onClose={() => setConfirm(null)}
        title={`Block ${partner.name}?`}
        description="This ends your pair. You won't see each other in Find Pair again, and they can't send you requests."
        actions={
          <>
            <Button variant="ghost" onClick={() => setConfirm(null)}>
              Cancel
            </Button>
            <Button variant="danger" loading={busy} onClick={() => void leave(true)}>
              Block and end pair
            </Button>
          </>
        }
      />
      <ReportDialog open={report} onClose={() => setReport(false)} userId={partner.id} name={partner.name} />
    </div>
  );
}
