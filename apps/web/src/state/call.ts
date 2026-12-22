import { useCallback, useEffect, useRef, useState } from 'react';
import type { CallEndReason, CallMode, SignalData } from '@f2s/shared';
import { endpoints } from '../lib/api';
import { ask, type ApiSocket } from '../lib/socket';
import { startRinging, stopRinging } from '../lib/sound';

export type CallPhase = 'idle' | 'calling' | 'incoming' | 'connecting' | 'active';
export type CameraFacing = 'user' | 'environment';

export interface CallApi {
  phase: CallPhase;
  mode: CallMode;
  startedAt: number | null;
  micOn: boolean;
  camOn: boolean;
  sharing: boolean;
  facing: CameraFacing;
  reconnecting: boolean;
  remoteMedia: { audio: boolean; video: boolean };
  localStream: MediaStream | null;
  remoteStream: MediaStream | null;
  start: (mode: CallMode) => Promise<void>;
  accept: () => Promise<void>;
  hangup: () => void;
  toggleMic: () => void;
  toggleCam: () => void;
  flipCam: () => Promise<void>;
  toggleScreenShare: () => Promise<void>;
  reset: () => void;
}

export const IDLE_CALL: CallApi = {
  phase: 'idle',
  mode: 'audio',
  startedAt: null,
  micOn: true,
  camOn: true,
  sharing: false,
  facing: 'user',
  reconnecting: false,
  remoteMedia: { audio: true, video: true },
  localStream: null,
  remoteStream: null,
  start: async () => undefined,
  accept: async () => undefined,
  hangup: () => undefined,
  toggleMic: () => undefined,
  toggleCam: () => undefined,
  flipCam: async () => undefined,
  toggleScreenShare: async () => undefined,
  reset: () => undefined,
};

const FALLBACK_ICE: RTCIceServer[] = [{ urls: 'stun:stun.l.google.com:19302' }];

const mediaErrorText = (err: unknown) => {
  const name = (err as DOMException)?.name;
  if (name === 'NotAllowedError' || name === 'SecurityError') return 'Allow microphone (and camera) access in your browser to call.';
  if (name === 'NotFoundError') return "We couldn't find a microphone on this device.";
  return "We couldn't start your microphone or camera.";
};

function isMobileDevice(): boolean {
  if (typeof window === 'undefined') return false;
  const coarse = window.matchMedia?.('(pointer: coarse)').matches ?? false;
  const uaMobile = /Android|iPhone|iPad|iPod|Mobile/i.test(navigator.userAgent);
  return coarse || uaMobile;
}

function cameraConstraints(extra: MediaTrackConstraints = {}): MediaTrackConstraints {
  const mobile = isMobileDevice();
  return {
    width: { ideal: mobile ? 720 : 1280 },
    height: { ideal: mobile ? 1280 : 720 },
    aspectRatio: { ideal: mobile ? 9 / 16 : 16 / 9 },
    ...extra,
  };
}

function screenConstraints(): MediaTrackConstraints {
  const mobile = isMobileDevice();
  return {
    width: { ideal: mobile ? 1080 : 1920, max: mobile ? 1440 : 2560 },
    height: { ideal: mobile ? 1920 : 1080, max: mobile ? 2560 : 1440 },
    aspectRatio: { ideal: mobile ? 9 / 16 : 16 / 9 },
    frameRate: { ideal: 60, max: 60 },
  };
}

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
  const [sharing, setSharing] = useState(false);
  const [facing, setFacing] = useState<CameraFacing>('user');
  const [reconnecting, setReconnecting] = useState(false);
  const [remoteMedia, setRemoteMedia] = useState({ audio: true, video: true });
  const [localStream, setLocalStream] = useState<MediaStream | null>(null);
  const [remoteStream, setRemoteStream] = useState<MediaStream | null>(null);

  const phaseRef = useRef<CallPhase>('idle');
  const modeRef = useRef<CallMode>('audio');
  const facingRef = useRef<CameraFacing>('user');
  const flippingRef = useRef(false);
  const sharingRef = useRef(false);
  const screenStreamRef = useRef<MediaStream | null>(null);
  const savedCamTrackRef = useRef<MediaStreamTrack | null>(null);
  const savedCamEnabledRef = useRef(true);
  const isCallerRef = useRef(false);
  const restartingRef = useRef(false);
  const restartAttemptsRef = useRef(0);
  const disconnectTimerRef = useRef<number | null>(null);
  const retryTimerRef = useRef<number | null>(null);
  const wakeLockRef = useRef<WakeLockSentinel | null>(null);
  const local = useRef<MediaStream | null>(null);
  const pcPromise = useRef<Promise<RTCPeerConnection> | null>(null);
  const queued = useRef<RTCIceCandidateInit[]>([]);

  const setPhaseBoth = useCallback((p: CallPhase) => {
    phaseRef.current = p;
    setPhase(p);
  }, []);

  const clearRecoveryTimers = useCallback(() => {
    if (disconnectTimerRef.current !== null) {
      window.clearTimeout(disconnectTimerRef.current);
      disconnectTimerRef.current = null;
    }
    if (retryTimerRef.current !== null) {
      window.clearTimeout(retryTimerRef.current);
      retryTimerRef.current = null;
    }
  }, []);

  const releaseWakeLock = useCallback(() => {
    const wl = wakeLockRef.current;
    wakeLockRef.current = null;
    void wl?.release().catch(() => undefined);
  }, []);

  const cleanup = useCallback(() => {
    stopRinging();
    clearRecoveryTimers();
    releaseWakeLock();
    const pc = pcPromise.current;
    pcPromise.current = null;
    void pc?.then((c) => c.close()).catch(() => undefined);
    local.current?.getTracks().forEach((t) => t.stop());
    local.current = null;
    screenStreamRef.current?.getTracks().forEach((t) => t.stop());
    screenStreamRef.current = null;
    savedCamTrackRef.current?.stop();
    savedCamTrackRef.current = null;
    savedCamEnabledRef.current = true;
    sharingRef.current = false;
    queued.current = [];
    facingRef.current = 'user';
    flippingRef.current = false;
    isCallerRef.current = false;
    restartingRef.current = false;
    restartAttemptsRef.current = 0;
    setLocalStream(null);
    setRemoteStream(null);
    setStartedAt(null);
    setMicOn(true);
    setCamOn(true);
    setSharing(false);
    setFacing('user');
    setReconnecting(false);
    setRemoteMedia({ audio: true, video: true });
    setPhaseBoth('idle');
  }, [clearRecoveryTimers, releaseWakeLock, setPhaseBoth]);

  const grabMedia = useCallback(
    async (m: CallMode) => {
      try {
        const stream = await navigator.mediaDevices.getUserMedia({
          audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true },
          video: m === 'video' ? cameraConstraints({ facingMode: 'user' }) : false,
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

  const sendIceRestartOffer = useCallback(
    async (pc: RTCPeerConnection) => {
      if (restartingRef.current || pc.signalingState === 'closed') return;
      restartingRef.current = true;
      try {
        const cfg = await endpoints.ice().catch(() => null);
        if (cfg?.iceServers.length) {
          try {
            pc.setConfiguration({ iceServers: cfg.iceServers, iceCandidatePoolSize: 4, bundlePolicy: 'max-bundle', rtcpMuxPolicy: 'require' });
          } catch {
            /* setConfiguration is optional in older engines */
          }
        }
        const offer = await pc.createOffer({ iceRestart: true });
        await pc.setLocalDescription(offer);
        socket?.emit('call:signal', { kind: 'offer', sdp: offer.sdp ?? '' });
      } catch {
        /* retry loop handles subsequent attempts if connection hasn't recovered */
      } finally {
        restartingRef.current = false;
      }
    },
    [socket],
  );

  const scheduleRecovery = useCallback(
    (pc: RTCPeerConnection, immediate = false) => {
      if (phaseRef.current === 'idle' || pc.signalingState === 'closed') return;
      if (retryTimerRef.current !== null) return;
      const delay = immediate ? 0 : Math.min(8000, 1500 * 2 ** Math.min(3, restartAttemptsRef.current));
      retryTimerRef.current = window.setTimeout(() => {
        retryTimerRef.current = null;
        if (phaseRef.current === 'idle' || pc.signalingState === 'closed') return;
        const broken =
          pc.connectionState === 'disconnected' ||
          pc.connectionState === 'failed' ||
          pc.iceConnectionState === 'disconnected' ||
          pc.iceConnectionState === 'failed';
        if (!broken) return;
        restartAttemptsRef.current += 1;
        if (isCallerRef.current) void sendIceRestartOffer(pc);
        else socket?.emit('call:signal', { kind: 'restart' });
        scheduleRecovery(pc, false);
      }, delay);
    },
    [sendIceRestartOffer, socket],
  );

  const makePc = useCallback(async () => {
    const cfg = await endpoints.ice().catch(() => ({ iceServers: FALLBACK_ICE }));
    const pc = new RTCPeerConnection({
      iceServers: cfg.iceServers.length ? cfg.iceServers : FALLBACK_ICE,
      iceCandidatePoolSize: 4,
      bundlePolicy: 'max-bundle',
      rtcpMuxPolicy: 'require',
    });
    pc.onicecandidate = (e) => {
      if (e.candidate) socket?.emit('call:signal', { kind: 'candidate', candidate: e.candidate.toJSON() as never });
    };
    pc.ontrack = (e) => setRemoteStream(e.streams[0] ?? new MediaStream([e.track]));

    const evaluateState = () => {
      const conn = pc.connectionState;
      const ice = pc.iceConnectionState;
      if (conn === 'connected' || ice === 'connected' || ice === 'completed') {
        clearRecoveryTimers();
        restartAttemptsRef.current = 0;
        setReconnecting(false);
        stopRinging();
        setStartedAt((s) => s ?? Date.now());
        setPhaseBoth('active');
        return;
      }
      if (conn === 'failed' || ice === 'failed') {
        setReconnecting(true);
        scheduleRecovery(pc, true);
        return;
      }
      if (conn === 'disconnected' || ice === 'disconnected') {
        setReconnecting(true);
        if (disconnectTimerRef.current === null) {
          disconnectTimerRef.current = window.setTimeout(() => {
            disconnectTimerRef.current = null;
            if (pc.connectionState === 'disconnected' || pc.iceConnectionState === 'disconnected') {
              scheduleRecovery(pc, true);
            }
          }, 2000);
        }
      }
    };

    pc.onconnectionstatechange = evaluateState;
    pc.oniceconnectionstatechange = evaluateState;
    local.current?.getTracks().forEach((t) => pc.addTrack(t, local.current!));
    return pc;
  }, [socket, clearRecoveryTimers, scheduleRecovery, setPhaseBoth]);

  const getPc = useCallback(() => (pcPromise.current ??= makePc()), [makePc]);

  const flushCandidates = useCallback(async (pc: RTCPeerConnection) => {
    for (const c of queued.current.splice(0)) await pc.addIceCandidate(c).catch(() => undefined);
  }, []);

  /* ---- actions ---- */

  const start = useCallback(
    async (m: CallMode) => {
      if (!socket || !enabled || phaseRef.current !== 'idle') return;
      isCallerRef.current = true;
      modeRef.current = m;
      setMode(m);
      if (!(await grabMedia(m))) {
        isCallerRef.current = false;
        return;
      }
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
    isCallerRef.current = false;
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

  const flipCam = useCallback(async () => {
    if (modeRef.current !== 'video' || !local.current || flippingRef.current || sharingRef.current) return;
    const oldTrack = local.current.getVideoTracks()[0];
    if (!oldTrack) return;

    flippingRef.current = true;
    const prevFacing = facingRef.current;
    const nextFacing: CameraFacing = prevFacing === 'user' ? 'environment' : 'user';
    const wasEnabled = oldTrack.enabled;
    const currentDeviceId = oldTrack.getSettings().deviceId;

    const devices = await navigator.mediaDevices.enumerateDevices().catch(() => [] as MediaDeviceInfo[]);
    const cameras = devices.filter((d) => d.kind === 'videoinput');
    const altCamera = cameras.find((d) => d.deviceId && d.deviceId !== currentDeviceId);

    // Release the active camera first so mobile hardware locks allow opening the opposite lens.
    oldTrack.stop();

    const tryVideo = async (constraints: MediaTrackConstraints) =>
      navigator.mediaDevices.getUserMedia({ audio: false, video: cameraConstraints(constraints) });

    let nextStream: MediaStream | null = null;
    try {
      nextStream = await tryVideo({ facingMode: { exact: nextFacing } });
    } catch {
      if (altCamera) {
        nextStream = await tryVideo({ deviceId: { exact: altCamera.deviceId } }).catch(() => null);
      }
    }

    if (!nextStream) {
      // Restore the previous camera so the user never loses video on a single-camera device.
      const restored =
        (await tryVideo({ facingMode: prevFacing }).catch(() => null)) ??
        (await tryVideo({}).catch(() => null));
      if (restored) {
        const track = restored.getVideoTracks()[0];
        if (track) {
          track.enabled = wasEnabled;
          const rebuilt = new MediaStream([...local.current.getAudioTracks(), track]);
          local.current = rebuilt;
          setLocalStream(rebuilt);
          const pc = await pcPromise.current?.catch(() => null);
          const sender = pc?.getSenders().find((s) => s.track?.kind === 'video');
          await sender?.replaceTrack(track).catch(() => undefined);
        }
      }
      notify('No other camera found on this device.');
      flippingRef.current = false;
      return;
    }

    const newTrack = nextStream.getVideoTracks()[0];
    if (!newTrack) {
      flippingRef.current = false;
      return;
    }
    newTrack.enabled = wasEnabled;

    const updated = new MediaStream([...local.current.getAudioTracks(), newTrack]);
    local.current = updated;
    setLocalStream(updated);

    const pc = await pcPromise.current?.catch(() => null);
    const sender = pc?.getSenders().find((s) => s.track?.kind === 'video');
    if (sender) await sender.replaceTrack(newTrack).catch(() => undefined);

    const reported = newTrack.getSettings().facingMode;
    const resolvedFacing: CameraFacing = reported === 'user' || reported === 'environment' ? reported : nextFacing;
    facingRef.current = resolvedFacing;
    setFacing(resolvedFacing);
    flippingRef.current = false;
  }, [notify]);

  const tuneVideoSender = useCallback(async (sender: RTCRtpSender | undefined, screen: boolean) => {
    if (!sender) return;
    try {
      const params = sender.getParameters();
      if (!params.encodings?.length) params.encodings = [{}];
      params.encodings[0].maxBitrate = screen ? 4_000_000 : 1_800_000;
      params.encodings[0].maxFramerate = screen ? 60 : 30;
      params.degradationPreference = screen ? 'maintain-framerate' : 'balanced';
      await sender.setParameters(params);
    } catch {
      /* setParameters fields vary across browsers; keep default encoding if rejected */
    }
  }, []);

  const findVideoSender = (pc: RTCPeerConnection | null | undefined) =>
    pc?.getSenders().find((s) => s.track?.kind === 'video') ??
    pc?.getTransceivers().find((t) => t.sender.track?.kind === 'video' || t.receiver.track?.kind === 'video')?.sender;

  const stopScreenShare = useCallback(async () => {
    if (!sharingRef.current) return;
    sharingRef.current = false;
    setSharing(false);

    const screenStream = screenStreamRef.current;
    screenStreamRef.current = null;
    screenStream?.getTracks().forEach((t) => {
      t.onended = null;
      t.stop();
    });

    const audioTracks = local.current?.getAudioTracks() ?? [];
    const audioOn = audioTracks.some((t) => t.enabled);
    const savedCam = savedCamTrackRef.current;
    savedCamTrackRef.current = null;

    const pc = await pcPromise.current?.catch(() => null);
    const sender = findVideoSender(pc);

    if (savedCam && savedCam.readyState === 'live') {
      savedCam.enabled = savedCamEnabledRef.current;
      const rebuilt = new MediaStream([...audioTracks, savedCam]);
      local.current = rebuilt;
      setLocalStream(rebuilt);
      setCamOn(savedCam.enabled);
      await sender?.replaceTrack(savedCam).catch(() => undefined);
      await tuneVideoSender(sender, false);
      socket?.emit('call:media', { audio: audioOn, video: savedCam.enabled });
      return;
    }

    const rebuilt = new MediaStream(audioTracks);
    local.current = rebuilt;
    setLocalStream(rebuilt);
    if (modeRef.current === 'video') setCamOn(false);
    await sender?.replaceTrack(null).catch(() => undefined);
    await tuneVideoSender(sender, false);
    socket?.emit('call:media', { audio: audioOn, video: false });
  }, [socket, tuneVideoSender]);

  const toggleScreenShare = useCallback(async () => {
    if (!socket || (phaseRef.current !== 'active' && phaseRef.current !== 'connecting')) return;
    if (sharingRef.current) {
      await stopScreenShare();
      return;
    }
    if (typeof navigator.mediaDevices?.getDisplayMedia !== 'function') {
      notify('Screen sharing is not supported in this browser.', 'error');
      return;
    }

    let displayStream: MediaStream;
    try {
      displayStream = await navigator.mediaDevices.getDisplayMedia({
        video: screenConstraints(),
        audio: false,
      });
    } catch (err) {
      const name = (err as { name?: string })?.name;
      if (name !== 'NotAllowedError' && name !== 'AbortError') {
        notify('Could not start screen sharing.', 'error');
      }
      return;
    }

    const screenTrack = displayStream.getVideoTracks()[0];
    if (!screenTrack) {
      displayStream.getTracks().forEach((t) => t.stop());
      return;
    }
    if ('contentHint' in screenTrack) {
      try {
        screenTrack.contentHint = 'detail';
      } catch {
        /* ignore unsupported contentHint */
      }
    }

    const currentCam = local.current?.getVideoTracks()[0] ?? null;
    if (currentCam && currentCam.readyState === 'live') {
      savedCamEnabledRef.current = currentCam.enabled;
      currentCam.enabled = false;
      savedCamTrackRef.current = currentCam;
    }

    screenStreamRef.current = displayStream;
    sharingRef.current = true;
    setSharing(true);

    const audioTracks = local.current?.getAudioTracks() ?? [];
    const updated = new MediaStream([...audioTracks, screenTrack]);
    local.current = updated;
    setLocalStream(updated);

    screenTrack.onended = () => {
      void stopScreenShare();
    };

    const pc = await pcPromise.current?.catch(() => null);
    if (pc) {
      const sender = findVideoSender(pc);
      if (sender) {
        await sender.replaceTrack(screenTrack).catch(() => undefined);
        await tuneVideoSender(sender, true);
      } else {
        const added = pc.addTrack(screenTrack, updated);
        await tuneVideoSender(added, true);
        if (pc.signalingState === 'stable') {
          try {
            const offer = await pc.createOffer();
            await pc.setLocalDescription(offer);
            socket.emit('call:signal', { kind: 'offer', sdp: offer.sdp ?? '' });
          } catch {
            /* connection recovery handles failed renegotiation */
          }
        }
      }
    }

    socket.emit('call:media', { audio: audioTracks.some((t) => t.enabled), video: true });
  }, [socket, stopScreenShare, tuneVideoSender, notify]);

  /* ---- signalling events ---- */
  useEffect(() => {
    if (!socket) return;

    const onIncoming = (p: { mode: CallMode; callId?: string }) => {
      if (phaseRef.current !== 'idle') return;
      modeRef.current = p.mode;
      setMode(p.mode);
      setPhaseBoth('incoming');
      startRinging();
      const callId = p.callId;
      if (callId && document.visibilityState === 'visible' && document.hasFocus()) {
        // Wait for a paint before treating a focused tab as having shown the ring.
        requestAnimationFrame(() => requestAnimationFrame(() => {
          if (socket.connected && phaseRef.current === 'incoming' &&
              document.visibilityState === 'visible' && document.hasFocus()) {
            socket.emit('call:ring-shown', { callId });
          }
        }));
      }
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
        if (d.kind === 'restart') {
          if (isCallerRef.current) void sendIceRestartOffer(pc);
          return;
        }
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

    const onSocketReconnect = () => {
      if (phaseRef.current !== 'active' && phaseRef.current !== 'connecting') return;
      void pcPromise.current?.then((pc) => {
        const broken =
          pc.connectionState === 'disconnected' ||
          pc.connectionState === 'failed' ||
          pc.iceConnectionState === 'disconnected' ||
          pc.iceConnectionState === 'failed';
        if (broken) scheduleRecovery(pc, true);
      });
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

    socket.on('connect', onSocketReconnect);
    socket.on('call:incoming', onIncoming);
    socket.on('call:accepted', onAccepted);
    socket.on('call:signal', onSignal);
    socket.on('call:media', onMedia);
    socket.on('call:ended', onEnded);
    return () => {
      socket.off('connect', onSocketReconnect);
      socket.off('call:incoming', onIncoming);
      socket.off('call:accepted', onAccepted);
      socket.off('call:signal', onSignal);
      socket.off('call:media', onMedia);
      socket.off('call:ended', onEnded);
    };
  }, [socket, getPc, flushCandidates, sendIceRestartOffer, scheduleRecovery, cleanup, hangup, notify, setPhaseBoth]);

  /* Keep the screen awake during active calls and notify the partner if the tab is actually closed. */
  useEffect(() => {
    if (phase !== 'connecting' && phase !== 'active') {
      releaseWakeLock();
      return;
    }
    const acquire = () => {
      if (document.visibilityState !== 'visible') return;
      void navigator.wakeLock?.request('screen').then((wl) => {
        if (phaseRef.current === 'connecting' || phaseRef.current === 'active') wakeLockRef.current = wl;
        else void wl.release().catch(() => undefined);
      }).catch(() => undefined);
    };
    acquire();
    const onVis = () => {
      if (document.visibilityState === 'visible') acquire();
    };
    const onBeforeUnload = (e: BeforeUnloadEvent) => {
      if (phaseRef.current !== 'idle') {
        e.preventDefault();
        e.returnValue = '';
      }
    };
    const onPageHide = () => {
      if (phaseRef.current !== 'idle') socket?.emit('call:end');
    };
    document.addEventListener('visibilitychange', onVis);
    window.addEventListener('beforeunload', onBeforeUnload);
    window.addEventListener('pagehide', onPageHide);
    return () => {
      document.removeEventListener('visibilitychange', onVis);
      window.removeEventListener('beforeunload', onBeforeUnload);
      window.removeEventListener('pagehide', onPageHide);
    };
  }, [phase, socket, releaseWakeLock]);

  /* leaving the page or losing the pair must never leave a camera light on */
  useEffect(() => {
    if (!enabled && phaseRef.current !== 'idle') cleanup();
  }, [enabled, cleanup]);
  useEffect(() => cleanup, [cleanup]);

  return { phase, mode, startedAt, micOn, camOn, sharing, facing, reconnecting, remoteMedia, localStream, remoteStream, start, accept, hangup, toggleMic, toggleCam, flipCam, toggleScreenShare, reset: cleanup };
}
