import { useCallback, useEffect, useRef, useState } from 'react';
import type { CallEndReason, CallMode, SignalData } from '@twyne/shared';
import { endpoints } from '../lib/api';
import { ask, type ApiSocket } from '../lib/socket';
import { startRinging, stopRinging } from '../lib/sound';

export type CallPhase = 'idle' | 'calling' | 'incoming' | 'connecting' | 'active';

export interface CallApi {
  phase: CallPhase;
  mode: CallMode;
  startedAt: number | null;
  micOn: boolean;
  camOn: boolean;
  remoteMedia: { audio: boolean; video: boolean };
  localStream: MediaStream | null;
  remoteStream: MediaStream | null;
  start: (mode: CallMode) => Promise<void>;
  accept: () => Promise<void>;
  hangup: () => void;
  toggleMic: () => void;
  toggleCam: () => void;
  reset: () => void;
}

export const IDLE_CALL: CallApi = {
  phase: 'idle',
  mode: 'audio',
  startedAt: null,
  micOn: true,
  camOn: true,
  remoteMedia: { audio: true, video: true },
  localStream: null,
  remoteStream: null,
  start: async () => undefined,
  accept: async () => undefined,
  hangup: () => undefined,
  toggleMic: () => undefined,
  toggleCam: () => undefined,
  reset: () => undefined,
};

const FALLBACK_ICE: RTCIceServer[] = [{ urls: 'stun:stun.l.google.com:19302' }];

const mediaErrorText = (err: unknown) => {
  const name = (err as DOMException)?.name;
  if (name === 'NotAllowedError' || name === 'SecurityError') return 'Allow microphone (and camera) access in your browser to call.';
  if (name === 'NotFoundError') return "We couldn't find a microphone on this device.";
  return "We couldn't start your microphone or camera.";
};

/**
 * 1:1 WebRTC. The server only relays signalling and ICE servers; media flows peer to peer (or via TURN).
 * The caller creates the offer after the callee accepts, so both sides always have their media ready.
 */
export function useCall(socket: ApiSocket | null, enabled: boolean, notify: (message: string, tone?: 'info' | 'error') => void): CallApi {
  const [phase, setPhase] = useState<CallPhase>('idle');
  const [mode, setMode] = useState<CallMode>('audio');
  const [startedAt, setStartedAt] = useState<number | null>(null);
  const [micOn, setMicOn] = useState(true);
  const [camOn, setCamOn] = useState(true);
  const [remoteMedia, setRemoteMedia] = useState({ audio: true, video: true });
  const [localStream, setLocalStream] = useState<MediaStream | null>(null);
  const [remoteStream, setRemoteStream] = useState<MediaStream | null>(null);

  const phaseRef = useRef<CallPhase>('idle');
  const local = useRef<MediaStream | null>(null);
  const pcPromise = useRef<Promise<RTCPeerConnection> | null>(null);
  const queued = useRef<RTCIceCandidateInit[]>([]);

  const setPhaseBoth = useCallback((p: CallPhase) => {
    phaseRef.current = p;
    setPhase(p);
  }, []);

  const cleanup = useCallback(() => {
    stopRinging();
    const pc = pcPromise.current;
    pcPromise.current = null;
    void pc?.then((c) => c.close()).catch(() => undefined);
    local.current?.getTracks().forEach((t) => t.stop());
    local.current = null;
    queued.current = [];
    setLocalStream(null);
    setRemoteStream(null);
    setStartedAt(null);
    setMicOn(true);
    setCamOn(true);
    setRemoteMedia({ audio: true, video: true });
    setPhaseBoth('idle');
  }, [setPhaseBoth]);

  const grabMedia = useCallback(
    async (m: CallMode) => {
      try {
        const stream = await navigator.mediaDevices.getUserMedia({
          audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true },
          video: m === 'video' ? { width: { ideal: 1280 }, height: { ideal: 720 }, facingMode: 'user' } : false,
        });
        local.current = stream;
        setLocalStream(stream);
        return stream;
      } catch (err) {
        notify(mediaErrorText(err), 'error');
        return null;
      }
    },
    [notify],
  );

  const makePc = useCallback(async () => {
    const cfg = await endpoints.ice().catch(() => ({ iceServers: FALLBACK_ICE }));
    const pc = new RTCPeerConnection({ iceServers: cfg.iceServers.length ? cfg.iceServers : FALLBACK_ICE });
    pc.onicecandidate = (e) => {
      if (e.candidate) socket?.emit('call:signal', { kind: 'candidate', candidate: e.candidate.toJSON() as never });
    };
    pc.ontrack = (e) => setRemoteStream(e.streams[0] ?? new MediaStream([e.track]));
    pc.onconnectionstatechange = () => {
      if (pc.connectionState === 'connected') {
        stopRinging();
        setStartedAt((s) => s ?? Date.now());
        setPhaseBoth('active');
      } else if (pc.connectionState === 'failed') {
        socket?.emit('call:end');
        notify('The call lost its connection.', 'error');
        cleanup();
      }
    };
    local.current?.getTracks().forEach((t) => pc.addTrack(t, local.current!));
    return pc;
  }, [socket, notify, cleanup, setPhaseBoth]);

  const getPc = useCallback(() => (pcPromise.current ??= makePc()), [makePc]);

  const flushCandidates = useCallback(async (pc: RTCPeerConnection) => {
    for (const c of queued.current.splice(0)) await pc.addIceCandidate(c).catch(() => undefined);
  }, []);

  /* ---- actions ---- */

  const start = useCallback(
    async (m: CallMode) => {
      if (!socket || !enabled || phaseRef.current !== 'idle') return;
      setMode(m);
      if (!(await grabMedia(m))) return;
      try {
        await ask(socket, 'call:invite', { mode: m });
        setPhaseBoth('calling');
        startRinging();
      } catch (err) {
        notify((err as Error).message, 'error');
        cleanup();
      }
    },
    [socket, enabled, grabMedia, notify, cleanup, setPhaseBoth],
  );

  const accept = useCallback(async () => {
    if (!socket || phaseRef.current !== 'incoming') return;
    stopRinging();
    let stream = await grabMedia(mode);
    if (!stream && mode === 'video') stream = await grabMedia('audio'); // camera denied: still answer with voice
    if (!stream) {
      socket.emit('call:end');
      cleanup();
      return;
    }
    try {
      await ask(socket, 'call:accept');
      setPhaseBoth('connecting');
      void getPc();
    } catch (err) {
      notify((err as Error).message, 'error');
      cleanup();
    }
  }, [socket, mode, grabMedia, getPc, notify, cleanup, setPhaseBoth]);

  const hangup = useCallback(() => {
    socket?.emit('call:end');
    cleanup();
  }, [socket, cleanup]);

  const toggleMic = useCallback(() => {
    const tracks = local.current?.getAudioTracks() ?? [];
    const next = !tracks.some((t) => t.enabled);
    tracks.forEach((t) => (t.enabled = next));
    setMicOn(next);
    socket?.emit('call:media', { audio: next, video: (local.current?.getVideoTracks() ?? []).some((t) => t.enabled) });
  }, [socket]);

  const toggleCam = useCallback(() => {
    const tracks = local.current?.getVideoTracks() ?? [];
    if (!tracks.length) return;
    const next = !tracks.some((t) => t.enabled);
    tracks.forEach((t) => (t.enabled = next));
    setCamOn(next);
    socket?.emit('call:media', { audio: (local.current?.getAudioTracks() ?? []).some((t) => t.enabled), video: next });
  }, [socket]);

  /* ---- signalling events ---- */
  useEffect(() => {
    if (!socket) return;

    const onIncoming = (p: { mode: CallMode }) => {
      if (phaseRef.current !== 'idle') return;
      setMode(p.mode);
      setPhaseBoth('incoming');
      startRinging();
    };

    const onAccepted = async () => {
      setPhaseBoth('connecting');
      stopRinging();
      try {
        const pc = await getPc();
        const offer = await pc.createOffer();
        await pc.setLocalDescription(offer);
        socket.emit('call:signal', { kind: 'offer', sdp: offer.sdp ?? '' });
      } catch {
        notify("We couldn't set up the call.", 'error');
        hangup();
      }
    };

    const onSignal = async (d: SignalData) => {
      try {
        const pc = await getPc();
        if (d.kind === 'offer') {
          await pc.setRemoteDescription({ type: 'offer', sdp: d.sdp });
          await flushCandidates(pc);
          const answer = await pc.createAnswer();
          await pc.setLocalDescription(answer);
          socket.emit('call:signal', { kind: 'answer', sdp: answer.sdp ?? '' });
        } else if (d.kind === 'answer') {
          await pc.setRemoteDescription({ type: 'answer', sdp: d.sdp });
          await flushCandidates(pc);
        } else if (pc.remoteDescription) {
          await pc.addIceCandidate(d.candidate as RTCIceCandidateInit).catch(() => undefined);
        } else {
          queued.current.push(d.candidate as RTCIceCandidateInit);
        }
      } catch {
        /* a bad signal is dropped; connection state handling reports real failures */
      }
    };

    const onMedia = (p: { audio: boolean; video: boolean }) => setRemoteMedia(p);

    const onEnded = (p: { reason: CallEndReason; durationSec: number }) => {
      const wasPhase = phaseRef.current;
      cleanup();
      if (wasPhase === 'idle') return;
      if (p.reason === 'missed') notify(wasPhase === 'calling' ? 'No answer.' : 'You missed a call.');
      else if (p.reason === 'declined') notify('Call declined.');
      else if (p.reason === 'disconnected' || p.reason === 'failed') notify('The call ended unexpectedly.', 'error');
    };

    socket.on('call:incoming', onIncoming);
    socket.on('call:accepted', onAccepted);
    socket.on('call:signal', onSignal);
    socket.on('call:media', onMedia);
    socket.on('call:ended', onEnded);
    return () => {
      socket.off('call:incoming', onIncoming);
      socket.off('call:accepted', onAccepted);
      socket.off('call:signal', onSignal);
      socket.off('call:media', onMedia);
      socket.off('call:ended', onEnded);
    };
  }, [socket, getPc, flushCandidates, cleanup, hangup, notify, setPhaseBoth]);

  /* leaving the page or losing the pair must never leave a camera light on */
  useEffect(() => {
    if (!enabled && phaseRef.current !== 'idle') cleanup();
  }, [enabled, cleanup]);
  useEffect(() => cleanup, [cleanup]);

  return { phase, mode, startedAt, micOn, camOn, remoteMedia, localStream, remoteStream, start, accept, hangup, toggleMic, toggleCam, reset: cleanup };
}
