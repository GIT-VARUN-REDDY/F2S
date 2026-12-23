import { RevealImage } from '../ui/RevealImage';
import { APK_FILENAME, APK_URL, LEGACY_APK_URL } from '../lib/download';
import { useSeo } from '../lib/seo';
import { Icon, type IconName } from '../ui/icons';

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
      { icon: 'sparkles', title: 'Compatibility', text: 'See what you share at a glance before you ask to pair.' },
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
      { icon: 'clock', title: 'Mood and online status', text: 'Share how you’re feeling with your pair.' },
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
      { icon: 'play', title: 'Watch together', text: 'Paste a YouTube link and play, pause and seek in sync.' },
      { icon: 'pencil', title: 'Shared whiteboard', text: 'Sketch, doodle and plan on one canvas, live.' },
      { icon: 'chat', title: 'Chat that follows you', text: 'Open chat from your Pair Space. Share photos, see when your pair is typing, and get read receipts.' },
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
      { icon: 'external', title: 'Install it, get pinged', text: 'Install the Android app and choose which notifications you allow in Android settings.' },
      { icon: 'trash', title: 'Delete any time', text: 'Remove your account and profile from Settings whenever you like.' },
    ],
  },
];

const STEPS = [
  { title: 'Build your profile', text: 'Add photos, interests and who you want to meet. Only finished profiles appear in Discover.' },
  { title: 'Find your pair', text: 'Scroll the deck, filter it down, and send a request with an icebreaker.' },
  { title: 'Get paired', text: 'When they accept, your private Pair Space unlocks for both of you.' },
  { title: 'Do things together', text: 'Play, draw, watch, chat and call, all in one place.' },
];

const FAQ = [
  {
    q: 'What is Pairzee?',
    a: 'Pairzee connects two real people. You find someone in Discover, send a pair request, and once they accept you both get a private Pair Space with games, a whiteboard, Watch Together, chat and calls.',
  },
  {
    q: 'Who can see my profile?',
    a: 'Only signed-in people who match your preferences can see your card in Discover, and only after you finish your profile. You can pause discovery in Settings, and block or report anyone at any time.',
  },
  {
    q: 'Can we watch videos or listen to music together?',
    a: 'Yes. Use Watch Together for YouTube: playback, pausing and seeking stay in sync.',
  },
  {
    q: 'Can I be paired with more than one person?',
    a: 'No. Pairzee keeps pairs focused: you have one active pair at a time. You can end a pair whenever you want and go back to Discover.',
  },
  {
    q: 'How do you keep people safe?',
    a: 'Profiles can be verified with a selfie check, every profile and your Pair Space have report and block options, and you can silence everything with Do Not Disturb. You must be 18 or older to use Pairzee.',
  },
  {
    q: 'Do calls and games work on my phone?',
    a: 'Pairzee is available as an Android app. Download the APK to find your pair, play games and call in the app. This site hosts the download and help pages.',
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

export default function Landing() {
  useSeo({ path: '/', jsonLd: JSON_LD });

  return (
    <div className="landing">
      <section className="hero" aria-labelledby="hero-title">
        <picture className="hero__art" aria-hidden="true">
          <source media="(max-width: 760px), (max-aspect-ratio: 1/1)" srcSet="/images/f2s-connection-mobile.webp" />
          <RevealImage src="/images/f2s-connection.webp" width={1862} height={845} alt="" fetchPriority="high" />
        </picture>
        <div className="container hero__content">
          <div className="hero__copy">
            <h1 className="hero__title" id="hero-title">
              <span>One real person,</span>
              <span>one real connection.</span>
            </h1>
            <p className="hero__lead">
              Pairzee pairs you with someone real, then opens a private space for the two of you: games, a whiteboard, watch parties, chat and calls.
            </p>
            <div className="hero__cta">
              <a
                href={APK_URL}
                download={APK_FILENAME}
                className="btn btn--primary btn--lg"
              >
                <Icon name="download" />
                Download Android 1.0.21 (.apk)
              </a>
            </div>
            <p className="hero__note">On 1.0.12 through 1.0.20? Install this update without uninstalling. On 1.0.10? It installs separately.</p>
            <p className="hero__note"><a href={LEGACY_APK_URL} download="pairzee.apk">Download the original 1.0.10 APK</a></p>
            <p className="hero__note">Android only. Free to join in the app. Ages 18+.</p>
          </div>
        </div>
      </section>

      <section className="section" id="features" aria-labelledby="features-title">
        <div className="container">
          <div className="section__head">
            <h2 className="section__title" id="features-title">
              Everything two people need, in one place
            </h2>
            <p className="section__lead">From the first hello to the fifth rematch, Pairzee covers the whole path.</p>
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
          <div className="cta glass glass--xl">
            <h2 id="cta-title">Your pair is out there.</h2>
            <p>Download Pairzee for Android to create your profile and meet someone ready to pair.</p>
            <div className="cta__actions">
              <a href={APK_URL} download={APK_FILENAME} className="btn btn--primary btn--lg">
                <Icon name="download" />
                Download Android 1.0.21 (.apk)
              </a>
            </div>
          </div>
        </div>
      </section>
    </div>
  );
}
