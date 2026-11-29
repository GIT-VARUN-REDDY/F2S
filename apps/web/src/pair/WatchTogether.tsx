import { useCallback, useEffect, useRef, useState, type FormEvent } from 'react';
import { parseYouTubeId, type WatchState } from '@f2s/shared';
import { ask } from '../lib/socket';
import { useAuth } from '../state/auth';
import { useLive } from '../state/live';
import { useToast } from '../state/toast';
import { Button } from '../ui/kit';
import { Icon } from '../ui/icons';

/* ---- the slice of the YouTube IFrame API we use ---- */
interface YTPlayer {
  loadVideoById(o: { videoId: string; startSeconds?: number }): void;
  playVideo(): void;
  pauseVideo(): void;
  seekTo(seconds: number, allowSeekAhead: boolean): void;
  getCurrentTime(): number;
  getPlayerState(): number;
  destroy(): void;
}
interface YTNamespace {
  Player: new (
    el: HTMLElement,
    opts: {
      width?: string;
      height?: string;
      videoId?: string;
      playerVars?: Record<string, string | number>;
      events?: {
        onReady?: () => void;
        onStateChange?: (e: { data: number }) => void;
        onAutoplayBlocked?: () => void;
        onError?: (e: { data: number }) => void;
      };
    },
  ) => YTPlayer;
}
declare global {
  interface Window {
    YT?: YTNamespace;
    onYouTubeIframeAPIReady?: () => void;
  }
}

const PLAYING = 1;
const PAUSED = 2;

let apiPromise: Promise<YTNamespace> | null = null;
function loadYouTube(): Promise<YTNamespace> {
  if (window.YT?.Player) return Promise.resolve(window.YT);
  apiPromise ??= new Promise<YTNamespace>((resolve, reject) => {
    const previous = window.onYouTubeIframeAPIReady;
    window.onYouTubeIframeAPIReady = () => {
      previous?.();
      resolve(window.YT!);
    };
    const s = document.createElement('script');
    s.src = 'https://www.youtube.com/iframe_api';
    s.async = true;
    s.onerror = () => {
      apiPromise = null;
      reject(new Error("YouTube couldn't be loaded. Check your connection and try again."));
    };
    document.head.appendChild(s);
  });
  return apiPromise;
}

const ERRORS: Record<number, string> = {
  2: "That video link isn't valid.",
  5: "Your browser couldn't play that video.",
  100: "That video isn't available.",
  101: "The owner doesn't allow this video to play outside YouTube. Try another.",
  150: "The owner doesn't allow this video to play outside YouTube. Try another.",
};

/**
 * Both people watch the same YouTube video, and either can play, pause or seek for both.
 * Position is compared against the server's clock, so a few seconds of network delay never drifts the two apart.
 */
export function WatchTogether() {
  const { socket, pair } = useLive();
  const { user } = useAuth();
  const toast = useToast();

  const [link, setLink] = useState('');
  const [watch, setWatch] = useState<WatchState | null>(null);
  const [blocked, setBlocked] = useState(false);
  const [loading, setLoading] = useState(true);

  const host = useRef<HTMLDivElement>(null);
  const player = useRef<YTPlayer | null>(null);
  const ready = useRef(false);
  const remote = useRef<WatchState | null>(null);
  const skew = useRef(0); // server clock minus ours
  const loadedId = useRef<string | null>(null);
  const quietUntil = useRef(0); // ignore player events we caused ourselves
  const expect = useRef({ at: 0, pos: 0 });
  const meId = user!.id;
  const partner = pair!.partner.name.split(' ')[0]!;

  const targetOf = (w: WatchState) => w.position + (w.playing ? Math.max(0, (Date.now() + skew.current - w.updatedAt) / 1000) : 0);

  const apply = useCallback((w: WatchState) => {
    remote.current = w;
    const p = player.current;
    if (!p || !ready.current || !w.videoId) return;
    const target = targetOf(w);
    const state = p.getPlayerState();

    if (loadedId.current !== w.videoId) {
      loadedId.current = w.videoId;
      quietUntil.current = performance.now() + 1500;
      p.loadVideoById({ videoId: w.videoId, startSeconds: target });
      if (!w.playing) window.setTimeout(() => p.pauseVideo(), 400);
    } else if (w.playing) {
      if (Math.abs(p.getCurrentTime() - target) > 1.2) {
        quietUntil.current = performance.now() + 900;
        p.seekTo(target, true);
      }
      if (state !== PLAYING) {
        quietUntil.current = performance.now() + 900;
        p.playVideo();
      }
    } else {
      if (state === PLAYING) {
        quietUntil.current = performance.now() + 900;
        p.pauseVideo();
      }
      if (Math.abs(p.getCurrentTime() - target) > 0.6) {
        quietUntil.current = performance.now() + 900;
        p.seekTo(target, true);
      }
    }
    expect.current = { at: performance.now(), pos: target };
  }, []);

  /* server state in, local state out */
  useEffect(() => {
    if (!socket) return;
    const onState = (w: WatchState) => {
      skew.current = w.serverTime - Date.now();
      setWatch(w);
      apply(w);
    };
    const sync = () =>
      ask<WatchState>(socket, 'watch:sync')
        .then(onState)
        .catch(() => undefined)
        .finally(() => setLoading(false));
    void sync();
    socket.on('connect', sync);
    socket.on('watch:state', onState);
    return () => {
      socket.off('connect', sync);
      socket.off('watch:state', onState);
    };
  }, [socket, apply]);

  /* create the player the first time there's something to watch */
  const hasVideo = !!watch?.videoId;
  useEffect(() => {
    if (!hasVideo || player.current || !host.current) return;
    let cancelled = false;
    loadYouTube()
      .then((YT) => {
        if (cancelled || !host.current) return;
        const mount = document.createElement('div');
        host.current.appendChild(mount);
        player.current = new YT.Player(mount, {
          width: '100%',
          height: '100%',
          playerVars: { playsinline: 1, rel: 0, modestbranding: 1, origin: window.location.origin },
          events: {
            onReady: () => {
              ready.current = true;
              if (remote.current) apply(remote.current);
            },
            onAutoplayBlocked: () => setBlocked(true),
            onError: (e) => toast.error(ERRORS[e.data] ?? "That video couldn't be played."),
            onStateChange: ({ data }) => {
              if (data === PLAYING) setBlocked(false);
              if (performance.now() < quietUntil.current || !socket) return;
              const pos = player.current?.getCurrentTime() ?? 0;
              if (data === PLAYING) socket.emit('watch:play', { position: pos });
              else if (data === PAUSED) socket.emit('watch:pause', { position: pos });
              expect.current = { at: performance.now(), pos };
            },
          },
        });
      })
      .catch((err: Error) => toast.error(err.message));
    return () => {
      cancelled = true;
    };
  }, [hasVideo, apply, socket, toast]);

  /* notice when someone scrubs the timeline: the player doesn't tell us directly */
  useEffect(() => {
    const t = window.setInterval(() => {
      const p = player.current;
      if (!p || !ready.current || !socket || performance.now() < quietUntil.current) return;
      const state = p.getPlayerState();
      if (state !== PLAYING && state !== PAUSED) return;
      const cur = p.getCurrentTime();
      const e = expect.current;
      const predicted = e.pos + (state === PLAYING ? (performance.now() - e.at) / 1000 : 0);
      if (Math.abs(cur - predicted) > 2) socket.emit('watch:seek', { position: cur });
      expect.current = { at: performance.now(), pos: cur };
    }, 1000);
    return () => window.clearInterval(t);
  }, [socket]);

  useEffect(
    () => () => {
      player.current?.destroy();
      player.current = null;
      ready.current = false;
      loadedId.current = null;
    },
    [],
  );

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (!parseYouTubeId(link)) {
      toast.error('Paste a YouTube link, like https://youtu.be/…');
      return;
    }
    socket?.emit('watch:load', { videoId: link.trim() });
    setLink('');
  };

  const by = watch?.by ? (watch.by === meId ? 'You' : partner) : null;

  return (
    <div className="watch">
      <form className="watch__form glass glass--md" onSubmit={submit} noValidate>
        <Icon name="play" />
        <label className="sr-only" htmlFor="watch-link">
          YouTube link
        </label>
        <input id="watch-link" className="input" type="url" inputMode="url" placeholder="Paste a YouTube link to watch together" value={link} onChange={(e) => setLink(e.target.value)} autoComplete="off" />
        <Button type="submit" variant="primary" disabled={!link.trim()}>
          {hasVideo ? 'Change video' : 'Start watching'}
        </Button>
      </form>

      {hasVideo ? (
        <div className="watch__stage glass glass--md">
          <div ref={host} className="watch__player" />
          {blocked ? (
            <button
              type="button"
              className="watch__join"
              onClick={() => {
                setBlocked(false);
                if (remote.current) {
                  quietUntil.current = performance.now() + 900;
                  player.current?.seekTo(targetOf(remote.current), true);
                  player.current?.playVideo();
                }
              }}
            >
              <Icon name="play" size={28} />
              Tap to join {partner}
            </button>
          ) : null}
        </div>
      ) : (
        <div className="watch__empty glass glass--md">
          <img
            className="watch__empty-img img-fade"
            src="/images/watch-party.jpg"
            alt=""
            decoding="async"
            ref={(el) => {
              if (el?.complete) el.classList.add('is-loaded');
            }}
            onLoad={(e) => e.currentTarget.classList.add('is-loaded')}
          />
          <h2>{loading ? 'Getting ready…' : 'Pick something to watch'}</h2>
          <p>Paste a YouTube link and you'll both watch the same moment. Anyone can play, pause or skip for both of you.</p>
        </div>
      )}

      <p className="watch__foot">
        {by ? (
          <span>
            {by} {watch?.playing ? 'pressed play' : 'paused'} last.
          </span>
        ) : (
          <span>Plays through YouTube, so ads and age limits work as usual.</span>
        )}
        <span>Both of you hear the video on your own device.</span>
      </p>
    </div>
  );
}
