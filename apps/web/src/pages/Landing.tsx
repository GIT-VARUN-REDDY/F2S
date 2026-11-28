import { useAuth } from '../state/auth';
import { useLive } from '../state/live';
import { Link } from '../lib/router';
import { useSeo } from '../lib/seo';
import { Avatar, Badge } from '../ui/kit';
import { Icon, type IconName } from '../ui/icons';
import { cx } from '../lib/format';

interface Feature {
  icon: IconName;
  title: string;
  text: string;
}
interface FeatureGroup {
  id: string;
  title: string;
  lead: string;
  items: Feature[];
}

const GROUPS: FeatureGroup[] = [
  {
    id: 'meet',
    title: 'Find someone worth pairing with',
    lead: 'Every card is a real person who finished their profile.',
    items: [
      { icon: 'compass', title: 'A 3D deck of real people', text: 'Scroll through profiles stacked in depth, with original photos and the details that matter.' },
      { icon: 'sliders', title: 'Filters that work', text: 'Narrow by gender, age, distance, interests, who is online now, or verified profiles only.' },
      { icon: 'sparkles', title: 'Compatibility and Daily Pick', text: 'See what you share at a glance, plus one standout match chosen for you each day.' },
      { icon: 'wave', title: 'Wave or send a heart', text: 'A light way to say hello before you ask to pair.' },
      { icon: 'undo', title: 'Undo a skip', text: 'Moved past someone by accident? Bring them straight back.' },
      { icon: 'badge', title: 'Verified badge', text: 'Profiles that passed a selfie check are marked, and you can filter to them.' },
    ],
  },
  {
    id: 'pair',
    title: 'Pair up, one request at a time',
    lead: 'Pairing is deliberate. When it happens, both people know.',
    items: [
      { icon: 'bell', title: 'Requests land in your bell', text: 'Pair requests arrive live. Accept or decline right from the notification panel.' },
      { icon: 'smile', title: 'Icebreakers', text: 'Attach a note or pick a prompt, so the first hello is easy.' },
      { icon: 'link', title: 'One pair at a time', text: 'While you are paired, your Pair Space is unlocked and new requests wait.' },
      { icon: 'clock', title: 'Mood and online status', text: 'Let your pair know if you are up for games, a chat or a movie.' },
      { icon: 'share', title: 'Invite link', text: 'Bring someone you already know, and get a ping when they join.' },
      { icon: 'trophy', title: 'Shared stats', text: 'Games played, wins and streaks, tracked together.' },
    ],
  },
  {
    id: 'space',
    title: 'A private space for the two of you',
    lead: 'Only a paired couple can enter. Nobody else can see in.',
    items: [
      { icon: 'gamepad', title: 'Two-player games', text: 'Tic-Tac-Toe, Connect 4, Chess and Pong, with instant rematches.' },
      { icon: 'globe', title: 'Shared browser', text: 'Both of you see the same page. One drives, and passing control takes one tap.' },
      { icon: 'play', title: 'Watch together', text: 'Paste a YouTube link and play, pause and seek in sync.' },
      { icon: 'pencil', title: 'Shared whiteboard', text: 'Sketch, doodle and plan on one canvas, live.' },
      { icon: 'chat', title: 'Chat that follows you', text: 'A floating chat button appears only when you are paired. Photos, typing and read receipts included.' },
      { icon: 'mic', title: 'Voice notes', text: 'Say it instead of typing it.' },
      { icon: 'video', title: 'Voice and video calls', text: 'Call from anywhere in your Pair Space without leaving the game.' },
      { icon: 'heart', title: 'Emoji bursts', text: 'Send a burst of hearts, fire or confetti across both screens.' },
    ],
  },
  {
    id: 'control',
    title: 'Safe, and yours to control',
    lead: 'You decide who reaches you, and when.',
    items: [
      { icon: 'flag', title: 'Report and block', text: 'One tap from any profile or from your Pair Space.' },
      { icon: 'moon', title: 'Do Not Disturb', text: 'Silence sounds and notifications without leaving.' },
      { icon: 'lock', title: 'Private by default', text: 'Only the two of you can open your Pair Space.' },
      { icon: 'sun', title: 'Light and dark themes', text: 'Pick whichever is easier on your eyes.' },
      { icon: 'external', title: 'Install it, get pinged', text: 'Add F2S to your home screen and turn on push notifications.' },
      { icon: 'trash', title: 'Delete any time', text: 'Remove your account and profile from Settings whenever you like.' },
    ],
  },
];

const STEPS = [
  { title: 'Build your profile', text: 'Add photos, interests and who you want to meet. Only finished profiles appear in Discover.' },
  { title: 'Find your pair', text: 'Scroll the deck, filter it down, and send a request with an icebreaker.' },
  { title: 'Get paired', text: 'When they accept, your private Pair Space unlocks for both of you.' },
  { title: 'Do things together', text: 'Play, browse, draw, watch, chat and call, all in one place.' },
];

const FAQ = [
  {
    q: 'What is F2S (Find2Some)?',
    a: 'F2S (Find2Some) connects two real people. You find someone in Discover, send a pair request, and once they accept you both get a private Pair Space with games, a shared browser, a whiteboard, Watch Together, chat and calls.',
  },
  {
    q: 'Who can see my profile?',
    a: 'Only signed-in people who match your preferences can see your card in Discover, and only after you finish your profile. You can pause discovery in Settings, and block or report anyone at any time.',
  },
  {
    q: 'How does the shared browser work?',
    a: 'You and your pair see the same live page. Only one of you controls it at a time: the driver can pass control with one tap, and the other can ask for it. Each pair gets its own isolated browser, which closes when you both leave.',
  },
  {
    q: 'Can we watch videos or listen to music together?',
    a: 'Yes. Use Watch Together for YouTube: playback, pausing and seeking stay in sync. Sound from websites is not shared in the shared browser, so Watch Together is the right tool for video and music.',
  },
  {
    q: 'Can I be paired with more than one person?',
    a: 'No. F2S keeps pairs focused: you have one active pair at a time. You can end a pair whenever you want and go back to Discover.',
  },
  {
    q: 'How do you keep people safe?',
    a: 'Profiles can be verified with a selfie check, every profile and your Pair Space have report and block options, and you can silence everything with Do Not Disturb. You must be 18 or older to use F2S.',
  },
  {
    q: 'Do calls and games work on my phone?',
    a: 'Yes. F2S runs in any modern browser on phones, tablets and computers, and it can be installed to your home screen. Calls ask for microphone and camera permission the first time.',
  },
];

const JSON_LD = {
  '@context': 'https://schema.org',
  '@graph': [
    {
      '@type': 'FAQPage',
      mainEntity: FAQ.map((f) => ({ '@type': 'Question', name: f.q, acceptedAnswer: { '@type': 'Answer', text: f.a } })),
    },
  ],
};

/** A static, illustrative Pair Space, built from the same components the real one uses. */
function PairSpacePreview() {
  const cells: Array<'x' | 'o' | ''> = ['x', 'o', 'x', '', 'x', 'o', 'o', '', 'x'];
  const win = new Set([0, 4, 8]);
  return (
    <div className="preview glass glass--xl" role="img" aria-label="Preview of an F2S Pair Space: a Tic-Tac-Toe game in progress next to a chat.">
      <div className="preview__bar" aria-hidden>
        <div className="preview__pair">
          <Avatar name="Asha" size={40} online />
          <Avatar name="Marco" size={40} online />
        </div>
        <div className="preview__who">
          <strong>Asha &amp; Marco</strong>
          <span>Paired for 12 days</span>
        </div>
      </div>
      <div className="preview__tabs" aria-hidden>
        {['Games', 'Browser', 'Draw', 'Watch'].map((t) => (
          <span key={t} className={cx('preview__tab', t === 'Games' && 'is-on')}>
            {t}
          </span>
        ))}
      </div>
      <div className="preview__stage" aria-hidden>
        <div className="pv-ttt">
          {cells.map((c, i) => (
            <span key={i} className={cx('pv-ttt__cell', c === 'x' && 'pv-ttt__cell--x', c === 'o' && 'pv-ttt__cell--o', win.has(i) && 'pv-ttt__cell--win')}>
              {c === 'x' ? '✕' : c === 'o' ? '◯' : ''}
            </span>
          ))}
        </div>
        <div className="preview__score">
          <div>
            <b>4 : 3</b>
            <small>Asha leads, two-game streak</small>
          </div>
          <div>
            <b>🔥 2</b>
            <small>Games won in a row</small>
          </div>
        </div>
      </div>
      <div className="preview__chat" aria-hidden>
        <span className="pv-bubble">Three in a row. Rematch?</span>
        <span className="pv-bubble pv-bubble--me">Always. Winner picks the movie 🍿</span>
      </div>
      <span className="preview__fab" aria-hidden>
        <Icon name="chat" />
        <Badge count={2} />
      </span>
    </div>
  );
}

function MockBrowser() {
  return (
    <div className="mockbrowser" role="img" aria-label="A shared browser where one person is driving and the other follows along.">
      <div className="mockbrowser__top" aria-hidden>
        <span className="mockbrowser__url">https://en.wikipedia.org/wiki/Aurora</span>
        <span className="mockbrowser__who">
          <Icon name="cursor" /> Asha drives
        </span>
      </div>
      <div className="mockbrowser__page" aria-hidden>
        <span className="mockbrowser__line mockbrowser__line--h" />
        <span className="mockbrowser__line" style={{ width: '92%' }} />
        <span className="mockbrowser__line" style={{ width: '86%' }} />
        <span className="mockbrowser__line" style={{ width: '94%' }} />
        <span className="mockbrowser__line" style={{ width: '60%' }} />
        <span className="mockbrowser__cursor">
          <Icon name="cursor" />
          <span>Marco</span>
        </span>
      </div>
    </div>
  );
}

export default function Landing() {
  const { user, status } = useAuth();
  const { pair } = useLive();
  const pending = status === 'loading';

  useSeo({ path: '/', jsonLd: JSON_LD });

  const primary = !user
    ? { to: '/signup', label: 'Get started free' }
    : !user.onboarded
      ? { to: '/onboarding', label: 'Finish your profile' }
      : pair
        ? { to: '/pair', label: 'Open your Pair Space' }
        : { to: '/discover', label: 'Find your pair' };
  const secondary = user ? { to: '/#features', label: 'See what you can do' } : { to: '/signin', label: 'Sign in' };

  return (
    <div className="landing">
      <section className="hero" aria-labelledby="hero-title">
        <div className="container hero__grid">
          <div>
            <h1 className="hero__title" id="hero-title">
              <span>Meet one person.</span>
              <span>Share one space.</span>
            </h1>
            <p className="hero__lead">
              F2S (Find2Some) pairs you with someone real, then opens a private space for the two of you: games, a shared browser, a whiteboard, watch parties, chat and calls.
            </p>
            <div className={cx('hero__cta', pending && 'is-pending')}>
              <Link to={primary.to} className="btn btn--primary btn--lg">
                {primary.label}
              </Link>
              <Link to={secondary.to} className="btn btn--glass btn--lg">
                {secondary.label}
              </Link>
            </div>
            <p className={cx('hero__note', pending && 'is-pending')}>{user ? `Welcome back, ${user.name.split(' ')[0]}.` : 'Free to join. 18 and over only.'}</p>
          </div>
          <PairSpacePreview />
        </div>
      </section>

      <section className="section" id="features" aria-labelledby="features-title">
        <div className="container">
          <div className="section__head">
            <h2 className="section__title" id="features-title">
              Everything two people need, in one place
            </h2>
            <p className="section__lead">From the first hello to the fifth rematch, F2S covers the whole path.</p>
          </div>
          {GROUPS.map((g) => (
            <div className="fgroup" key={g.id}>
              <div className="fgroup__intro">
                <h3 className="fgroup__title">{g.title}</h3>
                <p className="fgroup__lead">{g.lead}</p>
              </div>
              <ul className="flist">
                {g.items.map((f) => (
                  <li className="fitem" key={f.title}>
                    <span className="fitem__icon" aria-hidden>
                      <Icon name={f.icon} />
                    </span>
                    <div>
                      <h4>{f.title}</h4>
                      <p>{f.text}</p>
                    </div>
                  </li>
                ))}
              </ul>
            </div>
          ))}
        </div>
      </section>

      <section className="section" id="how" aria-labelledby="how-title">
        <div className="container">
          <div className="section__head">
            <h2 className="section__title" id="how-title">
              From stranger to teammate in four steps
            </h2>
          </div>
          <ol className="steps">
            {STEPS.map((s) => (
              <li className="step" key={s.title}>
                <h3>{s.title}</h3>
                <p>{s.text}</p>
              </li>
            ))}
          </ol>
        </div>
      </section>

      <section className="section" aria-labelledby="browser-title">
        <div className="container">
          <div className="showcase glass glass--xl">
            <div>
              <h2 className="section__title" id="browser-title">
                One browser. Two people. One in control.
              </h2>
              <p className="section__lead">Shop for a gift, plan a trip, or play a browser game together, with nothing to install or share.</p>
              <ul className="showcase__list">
                {[
                  'Both of you see every scroll and click the moment it happens.',
                  'Only the driver can click and type. Pass control in one tap, or ask for it.',
                  'Every pair gets its own isolated browser that closes when you leave.',
                  'Website audio is not shared. For movies and music, use Watch Together.',
                ].map((t) => (
                  <li key={t}>
                    <Icon name="check" />
                    <span>{t}</span>
                  </li>
                ))}
              </ul>
            </div>
            <MockBrowser />
          </div>
        </div>
      </section>

      <section className="section" id="faq" aria-labelledby="faq-title">
        <div className="container">
          <div className="section__head">
            <h2 className="section__title" id="faq-title">
              Questions, answered
            </h2>
          </div>
          <div className="faq">
            {FAQ.map((f) => (
              <details className="glass glass--md" key={f.q}>
                <summary>{f.q}</summary>
                <p>{f.a}</p>
              </details>
            ))}
          </div>
        </div>
      </section>

      <section className="section" aria-labelledby="cta-title">
        <div className="container">
          <div className={cx('cta glass glass--xl', pending && 'is-pending')}>
            <h2 id="cta-title">{user ? (pair ? 'Your pair is waiting.' : 'Ready to meet your pair?') : 'Your pair is out there.'}</h2>
            <p>{user ? 'Jump back in and make something happen.' : 'Create your profile in two minutes and start meeting people who are ready to pair.'}</p>
            <Link to={primary.to} className="btn btn--primary btn--lg">
              {primary.label}
            </Link>
          </div>
        </div>
      </section>
    </div>
  );
}
