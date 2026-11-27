import { useEffect, useRef, useState, type RefObject } from 'react';
import { clock, cx } from '../lib/format';
import { useCallState, useLive } from '../state/live';
import { Avatar, IconButton } from '../ui/kit';

/** Attaches a MediaStream to a media element (React can't set srcObject declaratively). */
function useStream(ref: RefObject<HTMLMediaElement | null>, stream: MediaStream | null) {
  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    el.srcObject = stream;
    if (stream) void el.play().catch(() => undefined);
  }, [ref, stream]);
}

function useElapsed(startedAt: number | null): string {
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => {
    if (!startedAt) return;
    setNow(Date.now());
    const t = window.setInterval(() => setNow(Date.now()), 1000);
    return () => window.clearInterval(t);
  }, [startedAt]);
  return startedAt ? clock(Math.max(0, Math.floor((now - startedAt) / 1000))) : '0:00';
}

/**
 * Ringing, connecting and in-call UI. The call lives in a floating window rather than a modal so
 * people can keep playing, browsing or drawing while they talk.
 */
export function CallOverlay() {
  const call = useCallState();
  const { pair } = useLive();
  const [expanded, setExpanded] = useState(false);
  const remote = useRef<HTMLVideoElement>(null);
  const local = useRef<HTMLVideoElement>(null);
  useStream(remote, call.remoteStream);
  useStream(local, call.localStream);
  const elapsed = useElapsed(call.startedAt);

  useEffect(() => {
    if (call.phase === 'idle') setExpanded(false);
  }, [call.phase]);

  if (call.phase === 'idle' || !pair) return null;
  const partner = pair.partner;
  const video = call.mode === 'video';
  const live = call.phase === 'connecting' || call.phase === 'active';

  if (call.phase === 'incoming') {
    return (
      <div className="ring glass glass--solid glass--xl" role="alertdialog" aria-labelledby="ring-title" aria-describedby="ring-sub">
        <Avatar name={partner.name} photo={partner.photo} size={52} />
        <div className="grow">
          <p id="ring-title" className="ring__title">
            {partner.name}
          </p>
          <p id="ring-sub" className="ring__sub">
            Incoming {video ? 'video' : 'voice'} call
          </p>
        </div>
        <IconButton icon="phoneOff" label="Decline call" tone="danger" round onClick={call.hangup} />
        <IconButton icon={video ? 'video' : 'phone'} label="Answer call" tone="glass" round className="ring__answer" onClick={() => void call.accept()} />
      </div>
    );
  }

  if (call.phase === 'calling') {
    return (
      <div className="ring glass glass--solid glass--xl" role="status" aria-live="polite">
        <Avatar name={partner.name} photo={partner.photo} size={52} />
        <div className="grow">
          <p className="ring__title">Calling {partner.name}…</p>
          <p className="ring__sub">{video ? 'Video' : 'Voice'} call</p>
        </div>
        <IconButton icon="phoneOff" label="Cancel call" tone="danger" round onClick={call.hangup} />
      </div>
    );
  }

  const showRemoteVideo = video && call.remoteMedia.video && call.remoteStream;

  return (
    <section
      className={cx('call glass glass--solid glass--xl', video && 'call--video', expanded && 'call--full')}
      aria-label={`${video ? 'Video' : 'Voice'} call with ${partner.name}`}
    >
      {/* the remote element is always mounted so voice calls are audible too */}
      <video ref={remote} className={cx('call__remote', !showRemoteVideo && 'is-hidden')} autoPlay playsInline />

      {!showRemoteVideo ? (
        <div className="call__avatar">
          <Avatar name={partner.name} photo={partner.photo} size={video ? 88 : 40} />
        </div>
      ) : null}

      {video && call.camOn && call.localStream ? <video ref={local} className="call__local" autoPlay playsInline muted aria-label="Your camera" /> : null}

      <div className="call__bar">
        <div className="call__who">
          <span className="call__name truncate">{partner.name}</span>
          <span className="call__time" aria-live="off">
            {call.phase === 'connecting' ? 'Connecting…' : elapsed}
            {!call.remoteMedia.audio && live ? ' · muted' : ''}
          </span>
        </div>
        <div className="call__actions">
          <IconButton icon={call.micOn ? 'mic' : 'micOff'} label={call.micOn ? 'Mute microphone' : 'Unmute microphone'} tone="glass" round on={!call.micOn} onClick={call.toggleMic} aria-pressed={!call.micOn} />
          {video ? (
            <IconButton icon={call.camOn ? 'video' : 'videoOff'} label={call.camOn ? 'Turn camera off' : 'Turn camera on'} tone="glass" round on={!call.camOn} onClick={call.toggleCam} aria-pressed={!call.camOn} />
          ) : null}
          {video ? <IconButton icon="expand" label={expanded ? 'Shrink video' : 'Enlarge video'} tone="glass" round onClick={() => setExpanded((e) => !e)} aria-pressed={expanded} /> : null}
          <IconButton icon="phoneOff" label="End call" tone="danger" round className="call__end" onClick={call.hangup} />
        </div>
      </div>
    </section>
  );
}
