import type { ReactNode } from 'react';
import { Link } from '../lib/router';
import { useSeo } from '../lib/seo';

type Page = 'safety' | 'privacy' | 'terms';

const CONTACT = import.meta.env.VITE_CONTACT_EMAIL;
const UPDATED = 'November 2026';

const Contact = () => (
  <>
    <h2>Contact</h2>
    <p>
      {CONTACT ? (
        <>
          Questions about this page, or need to reach us? Email <a href={`mailto:${CONTACT}`}>{CONTACT}</a>.
        </>
      ) : (
        <>You can report a person or a problem at any time from inside Pairzee. Open their profile menu or your Pair Space menu and choose Report.</>
      )}
    </p>
  </>
);

const CONTENT: Record<Page, { title: string; description: string; body: ReactNode }> = {
  safety: {
    title: 'Safety',
    description: 'How Pairzee keeps people safe: verified profiles, report and block, Do Not Disturb, and tips for meeting people online.',
    body: (
      <>
        <p>Pairzee is built around one-to-one connection, so safety is part of every screen. These are the tools you have, and a few habits that help.</p>

        <h2>Tools you control</h2>
        <ul>
          <li>
            <strong>Report.</strong> Every profile card and your Pair Space has a Report option. Reports are private and reviewed by a moderator.
          </li>
          <li>
            <strong>Block.</strong> Blocked people disappear from Discover and cannot send you requests. Manage them in Settings.
          </li>
          <li>
            <strong>End a pair.</strong> You can end your pair at any time from Pair Space. It closes the shared space for both of you.
          </li>
          <li>
            <strong>Verified badge.</strong> People who pass a selfie check show a badge, and you can filter Discover to verified profiles only.
          </li>
          <li>
            <strong>Do Not Disturb.</strong> Silences sounds and notifications without hiding your account.
          </li>
          <li>
            <strong>Pause discovery.</strong> Turn off “Show me in Discover” in Settings to stop appearing to new people.
          </li>
        </ul>

        <h2>Good habits</h2>
        <ul>
          <li>Keep personal details, like your address, workplace and financial information, out of chat until you truly know someone.</li>
          <li>Try a voice or video call in Pairzee before moving to another app.</li>
          <li>Never send money or gift cards to someone you met online, whatever the reason.</li>
          <li>Trust your instincts. If something feels wrong, end the pair and report it.</li>
          <li>Pairzee is for adults. You must be 18 or older. If you think someone is underage, report them.</li>
        </ul>

        <h2>In an emergency</h2>
        <p>If you or someone else is in immediate danger, contact your local emergency services first.</p>
        <Contact />
      </>
    ),
  },
  privacy: {
    title: 'Privacy Policy',
    description: 'What Pairzee collects, why, who it is shared with, and the controls you have over your data.',
    body: (
      <>
        <p>This page explains what Pairzee collects, why, and the choices you have. We keep it short on purpose.</p>

        <h2>What we collect</h2>
        <ul>
          <li>
            <strong>Account details:</strong> your email, name and password (stored as a one-way hash), or your Google account identifier if you sign in with Google.
          </li>
          <li>
            <strong>Profile:</strong> date of birth, gender, who you want to meet, interests, bio, city and photos.
          </li>
          <li>
            <strong>Location (optional):</strong> only if you choose “Use my location”. It is used to sort and filter by distance and is never shown to others as coordinates.
          </li>
          <li>
            <strong>Activity:</strong> pair requests, waves and hearts, chat messages, photos and voice notes you send, game results, and whether you are online. For usage analytics, we also record signed-in app opens, recent activity times, and the last page visited. Only moderators can view per-account analytics.
          </li>
          <li>
            <strong>Verification selfie (optional):</strong> reviewed by a moderator and never shown to other people.
          </li>
          <li>
            <strong>Device information:</strong> an Android app registration token used to route notifications, plus basic technical logs needed to run and secure the service.
          </li>
        </ul>

        <h2>Calls and temporary chat delivery</h2>
        <ul>
          <li>We do not record voice or video calls. Calls travel directly between you and your pair where possible, or through a relay server that passes encrypted media along.</li>
        </ul>
        <p>
          Pairzee keeps an encrypted copy of chat messages on its servers so your pair can receive them even if the app was closed. The app can retrieve those copies for up to 24 hours, or until the pair ends. After expiry, an automated database process removes the copies. Chat is not end-to-end encrypted.
        </p>
        <p>Photos and voice notes shared in chat are stored separately by our media provider. The 24-hour limit applies to the message delivery copy, not to the media files themselves.</p>

        <h2>Who we share it with</h2>
        <p>
          We do not sell your data. Your profile is shown to other signed-in adults who match your preferences, and only if you are discoverable. We use service providers to run Pairzee: media storage and delivery (Cloudinary), hosting and database providers,
          optional Google sign-in, and Firebase Cloud Messaging (FCM) for Android notifications. Chat alerts do not contain the message text. These providers process data to provide their services.
        </p>

        <h2>Your choices</h2>
        <ul>
          <li>Edit your profile, photos and mood any time.</li>
          <li>Hide yourself from Discover, or switch on Do Not Disturb, in Settings.</li>
          <li>Block or report people.</li>
          <li>Control which notifications are displayed from your Android notification settings.</li>
          <li>Delete your account in Settings. This removes your profile, photos, pair and messages.</li>
        </ul>

        <h2>Children</h2>
        <p>Pairzee is only for people aged 18 and over. We remove accounts that we learn belong to someone younger.</p>
        <Contact />
      </>
    ),
  },
  terms: {
    title: 'Terms of Service',
    description: 'The rules for using Pairzee: eligibility, respectful behaviour, content, safety and your account.',
    body: (
      <>
        <p>By creating an account or using Pairzee you agree to these terms. If you do not agree, please do not use the service.</p>

        <h2>Who can use Pairzee</h2>
        <p>You must be at least 18 and legally able to enter this agreement. You must give accurate information, use your own photos, and keep one account.</p>

        <h2>How to behave</h2>
        <ul>
          <li>Be respectful. No harassment, hate, threats, or unwanted sexual content.</li>
          <li>Do not impersonate anyone, run scams, spam people, or ask for money.</li>
          <li>Do not share illegal content or anything involving minors.</li>
          <li>Do not misuse the shared browser: it must not be used to access illegal content, to attack other sites or services, or to reach private networks.</li>
          <li>Do not try to break, probe or overload Pairzee, or collect other people’s data.</li>
        </ul>

        <h2>Your content</h2>
        <p>
          You own what you post. You give Pairzee a limited licence to store, process and display it so the service can work, for example showing your profile to people in Discover and delivering your messages to your pair. You are responsible for what you share and must
          have the right to share it.
        </p>

        <h2>Pairs and safety</h2>
        <p>Pairzee introduces people, but we cannot vouch for anyone. Use your judgement, read our <Link to="/safety">Safety</Link> page, and report anything that concerns you. We may remove content or suspend accounts that break these terms.</p>

        <h2>Ending your account</h2>
        <p>You can delete your account at any time in Settings. We may suspend or end accounts that violate these terms or put others at risk.</p>

        <h2>The service</h2>
        <p>We work hard to keep Pairzee running, but it is provided “as is”. Features such as calls and the shared browser depend on your connection and device, and may not always be available. To the extent the law allows, Pairzee is not liable for indirect or consequential losses.</p>

        <h2>Changes</h2>
        <p>We may update these terms. If a change is significant we will tell you in the app. Continuing to use Pairzee after a change means you accept it.</p>
        <Contact />
      </>
    ),
  },
};

export default function Legal({ page }: { page: Page }) {
  const c = CONTENT[page];
  useSeo({ title: c.title, description: c.description, path: `/${page}` });
  return (
    <div className="page container container--narrow">
      <article className="prose glass glass--xl">
        <h1>{c.title}</h1>
        <p className="updated">Last updated {page === 'privacy' ? 'December 2026' : UPDATED}</p>
        {c.body}
      </article>
    </div>
  );
}
