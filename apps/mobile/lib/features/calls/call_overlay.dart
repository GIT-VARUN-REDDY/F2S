import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../core/native_call_bridge.dart';
import '../../theme/pairzee_theme.dart';
import 'active_call_controller.dart';
import 'call_back_handler.dart';
import 'call_picture_in_picture.dart';
import 'call_recovery.dart';
import 'call_screen.dart';
import 'call_signal_queue.dart';
import 'outgoing_ringback.dart';
import 'reconnecting_tone.dart';
import 'remote_voice_ring.dart';
import 'screen_share_session.dart';

class CallOverlay extends StatefulWidget {
  const CallOverlay({
    super.key, required this.appState, this.obscuresWatch,
    this.nativePictureInPicture,
  });
  final AppState appState;

  /// Owned by the app shell so embedded media can pause while concealed.
  final ValueNotifier<bool>? obscuresWatch;
  final ValueNotifier<bool>? nativePictureInPicture;

  @override
  State<CallOverlay> createState() => CallOverlayState();
}

class CallOverlayState extends State<CallOverlay> {
  PairzeeCallPhase _phase = PairzeeCallPhase.idle;
  bool _video = false, _mic = true, _camera = false, _speaker = false;
  bool _partnerCamera = true, _minimized = false, _caller = false;
  final _recovery = CallRecovery();
  String? _restartOfferSdp, _lastRemoteOfferSdp, _lastRemoteAnswerSdp;
  String? _lastLocalAnswerSdp;
  DateTime? _lastIceOfferAt;
  final _restartCandidates = <Map<String, dynamic>>[];
  DateTime? _connectedAt;
  int _epoch = 0;
  Timer? _phaseTimeout, _clock;
  RTCPeerConnection? _pc;
  // Stay closed unless this build includes the matching Android projection
  // patch and has been explicitly qualified for screen capture.
  static const _screenShareCompiled =
      bool.fromEnvironment('PAIRZEE_SCREEN_SHARE_NATIVE');
  static const _screenCaptureEvents = EventChannel('app.pairzee/screen_capture');
  static const _screenCapture =
      MethodChannel('app.pairzee/screen_capture_control');
  bool get _supportsScreenShare => _screenShareCompiled &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android;
  ScreenShareSession<MediaStream>? _screenShare;
  RemoteAudioStats? _remoteAudioStats;
  bool _partnerMic = true;
  MediaStream? _localStream, _remoteStream;
  RTCVideoRenderer? _localRenderer, _remoteRenderer;
  bool _remoteFirstFrame = false, _remoteVideoReady = false;
  CallSignalQueue? _signals;
  final _candidates = <RTCIceCandidate>[];
  bool _remoteDescription = false;
  String? _incomingCallId;
  String? _serverCallId;
  bool _remoteSystemHold = false;
  bool _holdSocketOnline = false;
  bool get _onHold => _activeCall.systemHold.value || _remoteSystemHold;
  AndroidCallAction? _pendingAndroidAction;
  AppLifecycleListener? _nativeLifecycle;
  final _activeCall = ActiveCallController();
  final _ringback = OutgoingRingback();
  final _reconnectingTone = ReconnectingTone();
  (String?, String?)? _callScope;

  final List<StreamSubscription<dynamic>> _listeners = [];
  AppState get _app => widget.appState;

  @override
  void initState() {
    super.initState();
    _app.addListener(_checkCallScope);
    _activeCall.pictureInPicture.addListener(_pictureInPictureChanged);
    _activeCall.systemHold.addListener(_localHoldChanged);
    if (NativeCallBridge.available) {
      _nativeLifecycle = AppLifecycleListener(onResume: _readAndroidAction);
      NativeCallBridge.setActionListener(_readAndroidAction);
      _readAndroidAction();
    }
    if (_supportsScreenShare) {
      _listeners.add(_screenCaptureEvents.receiveBroadcastStream().listen(
        (Object? event) {
          if (event is Map && event['captureId'] is String) {
            final share = _screenShare;
            if (share != null) {
              unawaited(share.platformEnded(event['captureId'] as String));
            }
          }
        },
        onError: (Object _) {
          // Without stop events, fail closed rather than keep sending.
          final share = _screenShare;
          if (share != null) unawaited(share.end());
        },
      ));
    }
    _listeners.addAll([
      _app.onCallIncoming.listen((data) {
        _app.takeIncomingCall();
        _incoming(data);
      }),
      _app.onCallAccepted.listen((_) {
        if (mounted && _phase == PairzeeCallPhase.outgoing) {
          unawaited(_prepare(_epoch));
        }
      }),
      _app.onCallEnded.listen((data) {
        if (!mounted || _phase == PairzeeCallPhase.idle) return;
        final reason = data['reason'];
        _reset();
        if (reason == 'declined') _notice('Your pair declined the call.');
        if (reason == 'missed') _notice('No answer. Try calling again.');
        if (reason == 'disconnected') _notice('The call disconnected.');
      }),
      _app.onCallSignal.listen((data) => _signals?.add(data)),
      _app.onCallMedia.listen((data) {
        if (!mounted || _phase == PairzeeCallPhase.idle) return;
        if (data['systemHold'] case final bool held) {
          if (_serverCallId != null && data['callId'] == _serverCallId &&
              _remoteSystemHold != held) {
            setState(() => _remoteSystemHold = held);
            _applyHoldTracks();
          }
          return;
        }
        if (data['audio'] case final bool enabled) {
          setState(() => _partnerMic = enabled);
        }
        if (data['video'] case final bool enabled) {
          setState(() => _partnerCamera = enabled);
        }
      }),
    ]);
    if (_app.takeIncomingCall() case final pending?) {
      _incoming(pending);
    }
  }

  void _pictureInPictureChanged() {
    if (mounted) setState(() {});
  }

  void _checkCallScope() {
    final scope = _callScope;
    if (scope == null || _phase == PairzeeCallPhase.idle) return;
    if (scope.$1 != _app.user?.id ||
        (scope.$2 != null && scope.$2 != _app.user?.pairId)) {
      // An ended pairing or cleared session may never deliver call:ended.
      // Don't emit a hangup into what could now be a different pair.
      _reset();
      return;
    }
    final online = _app.socket?.connected == true;
    if (online == _holdSocketOnline) return;
    _holdSocketOnline = online;
    if (online) _sendHold();
  }

  void _incoming(Map<String, dynamic> data) {
    if (!mounted || _phase != PairzeeCallPhase.idle) return;
    _begin(video: data['mode'] == 'video', caller: false);
    _armTimeout(const Duration(seconds: 48), 'The incoming call expired.');
    final callId = data['callId'];
    if (callId is String) {
      _incomingCallId = callId;
      _serverCallId = callId;
      _applyAndroidAction();
      final epoch = _epoch;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_current(epoch) || _phase != PairzeeCallPhase.incoming ||
            WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
          return;
        }
        unawaited(_presentIncomingAlert(data, callId, epoch));
      });
    }
  }

  Future<void> _presentIncomingAlert(
    Map<String, dynamic> data, String callId, int epoch,
  ) async {
    bool current() => _current(epoch) &&
        _phase == PairzeeCallPhase.incoming &&
        _incomingCallId == callId &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (!current()) return;
    final account = _app.user;
    final pairId = account?.pairId;
    final expiresAt = data['expiresAt'];
    final ringOrder = data['ringOrder'];
    if (NativeCallBridge.available && account != null && !account.dnd &&
        pairId != null && expiresAt is int && ringOrder is int) {
      final presented = await NativeCallBridge.presentForeground({
        'type': 'native_call_ring_v2',
        'callId': callId,
        'recipientId': account.id,
        'pairId': pairId,
        'mode': _video ? 'video' : 'audio',
        'expiresAt': expiresAt.toString(),
        'ringOrder': ringOrder.toString(),
      });
      // A failed local presentation must not suppress the server's backup.
      if (!presented || !current()) return;
    }
    final socket = _app.socket;
    if (socket?.connected == true) {
      socket!.emit('call:ring-shown', {'callId': callId});
    }
  }

  void _readAndroidAction() {
    unawaited(NativeCallBridge.consumeAction().then((action) {
      if (!mounted || action == null) return;
      _pendingAndroidAction = action;
      _applyAndroidAction();
    }));
  }

  void _applyAndroidAction() {
    final action = _pendingAndroidAction;
    final id = _incomingCallId;
    if (action == null || id == null || _phase != PairzeeCallPhase.incoming) return;
    if (!action.appliesTo(
      id: id, account: _app.user?.id, pair: _app.user?.pairId, now: DateTime.now(),
    )) {
      _pendingAndroidAction = null;
      return;
    }
    _pendingAndroidAction = null;
    if (action.answer) {
      unawaited(_accept(nativeId: id));
    } else {
      final epoch = _epoch;
      unawaited(_ack('call:respond-native', {'callId': id, 'answer': false})
          .then((r) {
        if (!_current(epoch)) return;
        if (r['ok'] == true) {
          _reset();
        } else {
          _fail(r['error']?.toString() ?? 'Could not decline the call.');
        }
      }));
    }
  }

  bool _current(int epoch) =>
      mounted && epoch == _epoch && _phase != PairzeeCallPhase.idle;

  void _begin({required bool video, required bool caller}) {
    final epoch = ++_epoch;
    _callScope = (_app.user?.id, _app.user?.pairId);
    _holdSocketOnline = _app.socket?.connected == true;
    _signals = CallSignalQueue(onError: (error, stack) {
      if (_current(epoch)) _fail('Could not establish the call. Try again.');
    });
    setState(() {
      _phase = caller ? PairzeeCallPhase.outgoing : PairzeeCallPhase.incoming;
      _video = video;
      _caller = caller;
      _mic = true;
      _camera = video;
      _speaker = video;
      _partnerCamera = true;
      _minimized = false;
      _connectedAt = null;
    });
  }

  Future<Map<dynamic, dynamic>> _ack(String event, [Object? data]) async {
    final socket = _app.socket;
    if (socket == null || !socket.connected) {
      return {
        'ok': false,
        'error': 'Live connection is unavailable. Reconnect and try again.'
      };
    }
    final result = Completer<Map<dynamic, dynamic>>();
    socket.emitWithAck(event, data, ack: (reply) {
      if (!result.isCompleted) {
        result.complete(reply is Map
            ? reply
            : {'ok': false, 'error': 'Pairzee did not confirm the call.'});
      }
    });
    return result.future.timeout(const Duration(seconds: 7), onTimeout: () {
      return {
        'ok': false,
        'error': 'Pairzee did not confirm the call. Try again.'
      };
    });
  }

  void startCall(String mode) {
    if (_phase != PairzeeCallPhase.idle) return;
    if (_app.socket?.connected != true) {
      _notice('Live connection is unavailable. Reconnect and try again.');
      unawaited(_app.connectSocket());
      return;
    }
    _begin(video: mode == 'video', caller: true);
    _armTimeout(const Duration(seconds: 48), 'No answer. Try calling again.');
    final epoch = _epoch;
    unawaited(_ack('call:invite', {'mode': _video ? 'video' : 'audio'})
        .then((result) {
      if (!_current(epoch)) return;
      if (result['data'] case {'callId': final String id}) {
        _serverCallId = id;
        if (_activeCall.systemHold.value) _sendHold();
      }
      if (_phase != PairzeeCallPhase.outgoing) return;
      if (result['ok'] == true) {
        _ringback.start();
      } else {
        _fail(result['error']?.toString() ?? 'Could not start the call.');
      }
    }));
  }

  Future<void> _accept({String? nativeId}) async {
    if (_phase != PairzeeCallPhase.incoming) return;
    final epoch = _epoch;
    setState(() => _phase = PairzeeCallPhase.preparing);
    _armTimeout(
        const Duration(seconds: 35), 'The call did not connect. Try again.');
    final incomingId = _incomingCallId;
    if (incomingId != null) unawaited(NativeCallBridge.dismiss(incomingId));
    final result = nativeId == null ? await _ack('call:accept') :
        await _ack('call:respond-native', {'callId': nativeId, 'answer': true});
    if (!_current(epoch)) return;
    if (result['ok'] != true) {
      _fail(result['error']?.toString() ?? 'Could not accept the call.');
      return;
    }
    await _prepare(epoch);
  }

  Future<void> _prepare(int epoch) async {
    if (!_current(epoch)) return;
    _ringback.stop();
    setState(() => _phase = PairzeeCallPhase.preparing);
    _armTimeout(
        const Duration(seconds: 35), 'The call did not connect. Try again.');
    try {
      final ready = await Future.wait<Object>([
        ApiClient.iceServers().timeout(const Duration(seconds: 12)),
        _capture(epoch),
      ], eagerError: true);
      final ice = ready[0] as List<Map<String, dynamic>>;
      final local = ready[1] as MediaStream;
      if (!_current(epoch)) return;
      final pc = await createPeerConnection(
          {'iceServers': ice, 'sdpSemantics': 'unified-plan'});
      if (!_current(epoch)) {
        await _closePeer(pc);
        return;
      }
      _pc = pc;
      pc.onTrack = (event) {
        if (!_current(epoch) || _pc != pc) return;
        if (event.track.kind == 'audio') {
          setState(() => _remoteAudioStats = () => pc.getStats(event.track));
        }
        if (event.streams.isEmpty) return;
        // Unified plan can deliver the audio stream first. Do not attach a
        // texture until the video track arrives, and do not replace it with
        // an audio-only stream if event order differs on the receiver.
        if (event.track.kind == 'video') {
          _remoteStream = event.streams.first;
          _setRendererStream(_remoteRenderer, _remoteStream);
        } else {
          _remoteStream ??= event.streams.first;
        }
      };
      pc.onIceCandidate = (candidate) {
        if (!_current(epoch) ||
            _pc != pc ||
            (candidate.candidate?.isEmpty ?? true)) {
          return;
        }
        final signal = <String, dynamic>{
          'kind': 'candidate',
          'candidate': {
            'candidate': candidate.candidate,
            'sdpMid': candidate.sdpMid,
            'sdpMLineIndex': candidate.sdpMLineIndex,
          },
        };
        // The socket can drop after ICE began gathering. Replay the bounded
        // current-generation candidates when re-sending an offer or answer.
        if (_recovery.active && _restartCandidates.length < 64) {
          _restartCandidates.add(signal);
        }
        _sendSignal(signal);
      };
      pc.onIceConnectionState = (state) {
        if (!_current(epoch) || _pc != pc) return;
        switch (state) {
          case RTCIceConnectionState.RTCIceConnectionStateConnected:
          case RTCIceConnectionState.RTCIceConnectionStateCompleted:
            _markConnected();
          case RTCIceConnectionState.RTCIceConnectionStateDisconnected:
          case RTCIceConnectionState.RTCIceConnectionStateFailed:
            if (_connectedAt != null) {
              _recover(epoch, pc);
            } else if (state ==
                RTCIceConnectionState.RTCIceConnectionStateFailed) {
              _fail('Could not connect the call. Try a different network.');
            }
          default:
            break;
        }
      };

      for (final track in local.getTracks()) {
        if (!_current(epoch) || _pc != pc) return;
        final sender = await pc.addTrack(track, local);
        if (!_current(epoch) || _pc != pc) return;
        if (_video && _supportsScreenShare && track.kind == 'video') {
          _installScreenShare(sender, track, epoch, pc);
        }
      }
      if (!_current(epoch)) return;
      setState(() => _phase = PairzeeCallPhase.connecting);
      // A receiver may already have the offer and ICE packets in this queue.
      _signals?.ready((signal) => _applySignal(pc, epoch, signal));
      if (_video) unawaited(_prepareRenderers(epoch, local));
      unawaited(_routeAudio(_speaker));
      if (_caller) await _offer(pc, epoch);
    } catch (error) {
      if (!_current(epoch)) return;
      final detail = error.toString().toLowerCase();
      final denied =
          detail.contains('permission') || detail.contains('notallowed');
      _fail(denied
          ? (_video
              ? 'Allow camera and microphone access, then try again.'
              : 'Allow microphone access, then try again.')
          : 'Could not start the call. Check your connection and try again.');
    }
  }

  Future<MediaStream> _capture(int epoch) async {
    final local = await navigator.mediaDevices.getUserMedia({
      'audio': true,
      // A modest starting request reduces capture workload on Android.
      // WebRTC can still adapt bitrate to available bandwidth.
      'video': _video
          ? {
              'facingMode': 'user',
              'width': {'ideal': 480},
              'height': {'ideal': 640},
              'frameRate': {'ideal': 24, 'max': 24}
            }
          : false,
    });
    if (!_current(epoch)) {
      await _disposeStream(local, stop: true);
      return local;
    }
    _localStream = local;
    _applyHoldTracks();
    // _capture only runs once the peer accepted. Android 14+ requires the
    // app to be visible when a mic/camera service starts; don't wait for ICE.
    // A failed background lease must not block an ordinary in-app call.
    unawaited(_activeCall.start(
      video: _video,
      onEnd: () {
        if (_current(epoch)) endCall();
      },
    ));
    return local;
  }

  Future<void> _prepareRenderers(int epoch, MediaStream local) async {
    final localRenderer = RTCVideoRenderer(),
        remoteRenderer = RTCVideoRenderer();
    try {
      await Future.wait(
          [localRenderer.initialize(), remoteRenderer.initialize()]);
      if (!_current(epoch)) {
        await _disposeRenderer(localRenderer);
        await _disposeRenderer(remoteRenderer);
        return;
      }
      _localRenderer = localRenderer;
      _remoteRenderer = remoteRenderer;
      void updateRemoteVideoReadiness() {
        if (!_current(epoch) || _remoteRenderer != remoteRenderer ||
            !_remoteFirstFrame || _remoteVideoReady ||
            remoteRenderer.videoWidth <= 0 || remoteRenderer.videoHeight <= 0) {
          return;
        }
        setState(() => _remoteVideoReady = true);
      }

      remoteRenderer.onResize = updateRemoteVideoReadiness;
      remoteRenderer.onFirstFrameRendered = () {
        if (!_current(epoch) || _remoteRenderer != remoteRenderer) return;
        _remoteFirstFrame = true;
        updateRemoteVideoReadiness();
      };
      _setRendererStream(localRenderer, local);
      final remote = _remoteStream;
      if (remote?.getVideoTracks().isNotEmpty == true) {
        _setRendererStream(remoteRenderer, remote);
      }
      setState(() {});
    } catch (_) {
      await _disposeRenderer(localRenderer);
      await _disposeRenderer(remoteRenderer);
      if (_current(epoch)) {
        _notice('Video preview is unavailable. Audio may still work.');
      }
    }
  }

  void _setRendererStream(RTCVideoRenderer? renderer, MediaStream? stream) {
    if (renderer?.textureId != null) renderer!.srcObject = stream;
  }

  void _sendSignal(Map<String, dynamic> signal) {
    final socket = _app.socket;
    if (socket?.connected == true) socket!.emit('call:signal', signal);
  }

  Future<void> _offer(RTCPeerConnection pc, int epoch) async {
    final offer = await pc.createOffer();
    if (!_current(epoch) || _pc != pc) return;
    await pc.setLocalDescription(offer);
    if (_current(epoch) && _pc == pc) {
      _sendSignal({'kind': 'offer', 'sdp': offer.sdp});
    }
  }

  Future<void> _applySignal(
      RTCPeerConnection pc, int epoch, Map<String, dynamic> signal) async {
    if (!_current(epoch) || _pc != pc) return;
    final kind = signal['kind'];
    if (kind == 'offer' || kind == 'answer') {
      final sdp = signal['sdp'];
      if (sdp is! String || sdp.isEmpty) return;
      // Only the original caller offers, including during recovery. Ignore
      // duplicate answers; replay the identical answer to a retried offer.
      if (kind == 'offer' && _caller || kind == 'answer' && !_caller) return;
      if (kind == 'answer' && sdp == _lastRemoteAnswerSdp) return;
      if (kind == 'offer' && sdp == _lastRemoteOfferSdp) {
        if (_lastLocalAnswerSdp case final answer?) {
          _sendSignal({'kind': 'answer', 'sdp': answer});
          _resendRecoveryCandidates();
          return;
        }
      }
      final established = _connectedAt != null;
      if (kind == 'offer' && established) {
        _recover(epoch, pc);
        _restartCandidates.clear();
        _lastRemoteOfferSdp = sdp;
        _lastLocalAnswerSdp = null;
        _lastIceOfferAt = DateTime.now();
      }
      try {
        await pc.setRemoteDescription(RTCSessionDescription(sdp, kind as String));
        if (!_current(epoch) || _pc != pc) return;
        _remoteDescription = true;
        final pending = List<RTCIceCandidate>.of(_candidates);
        _candidates.clear();
        for (final candidate in pending) {
          if (!_current(epoch) || _pc != pc) return;
          await _addCandidate(pc, candidate, established);
        }
        if (kind == 'offer') {
          final answer = await pc.createAnswer();
          if (!_current(epoch) || _pc != pc) return;
          await pc.setLocalDescription(answer);
          if (!_current(epoch) || _pc != pc) return;
          _lastRemoteOfferSdp = sdp;
          _lastLocalAnswerSdp = answer.sdp;
          _sendSignal({'kind': 'answer', 'sdp': answer.sdp});
          if (established) _resendRecoveryCandidates();
        } else {
          _lastRemoteAnswerSdp = sdp;
          final hadPendingRestart = _restartOfferSdp != null;
          _restartOfferSdp = null;
          if (hadPendingRestart && _iceConnected(pc.iceConnectionState)) {
            _markConnected();
          }
        }
      } catch (_) {
        if (!established) rethrow;
        // A stale or out-of-order recovery packet is not an instruction to end
        // the call. Continue recovery within the existing deadline.
      }
    } else if (kind == 'candidate') {
      final raw = signal['candidate'];
      if (raw is! Map || raw['candidate'] is! String) return;
      final candidate = RTCIceCandidate(raw['candidate'] as String,
          raw['sdpMid'] as String?, (raw['sdpMLineIndex'] as num?)?.toInt());
      if (_remoteDescription) {
        await _addCandidate(pc, candidate, _connectedAt != null);
      } else if (_candidates.length < 128) {
        _candidates.add(candidate);
      }
    } else if (kind == 'restart' && _caller && _connectedAt != null) {
      _recover(epoch, pc);
    }
  }

  Future<void> _addCandidate(
    RTCPeerConnection pc,
    RTCIceCandidate candidate,
    bool established,
  ) async {
    try {
      await pc.addCandidate(candidate);
    } catch (_) {
      // A delayed candidate can belong to the pre-handoff ICE generation.
      if (!established) rethrow;
    }
  }

  bool _iceConnected(RTCIceConnectionState? state) =>
      state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
      state == RTCIceConnectionState.RTCIceConnectionStateCompleted;

  void _markConnected() {
    // Don't abandon a pending offer. Its answer can be lost while the old
    // media path briefly recovers; keep replaying until negotiation is stable.
    if (_restartOfferSdp != null) return;
    _reconnectingTone.stop();
    _phaseTimeout?.cancel();
    _recovery.stop();
    _connectedAt ??= DateTime.now();
    if (_phase != PairzeeCallPhase.active) {
      setState(() => _phase = PairzeeCallPhase.active);
      _sendHold();
    }
    _clock ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  void _resendRecoveryCandidates() {
    for (final candidate in _restartCandidates) {
      _sendSignal(candidate);
    }
  }

  void _recover(int epoch, RTCPeerConnection pc) {
    if (_recovery.active) return;
    setState(() => _phase = PairzeeCallPhase.reconnecting);
    _reconnectingTone.start();
    _recovery.start(
      attempt: (isCurrent) async {
        bool current() => isCurrent() && _current(epoch) && _pc == pc;
        if (!current() || _app.socket?.connected != true) return;
        if (_caller && _restartOfferSdp != null) {
          _sendSignal({'kind': 'offer', 'sdp': _restartOfferSdp});
          _resendRecoveryCandidates();
          return;
        }
        final last = _lastIceOfferAt;
        // Give each answered negotiation time to establish media before
        // asking for another offer, including on the receiver.
        if (last != null &&
            DateTime.now().difference(last) < const Duration(seconds: 8)) {
          return;
        }
        if (!_caller) {
          _sendSignal({'kind': 'restart'});
          return;
        }
        if (await pc.getSignalingState() !=
                RTCSignalingState.RTCSignalingStateStable ||
            !current() ||
            _app.socket?.connected != true) {
          return;
        }
        _restartCandidates.clear();
        final offer = await pc.createOffer({'iceRestart': true});
        final sdp = offer.sdp;
        if (!current() || sdp == null || sdp.isEmpty) return;
        // Keep the SDP while setLocalDescription is in flight. An ICE event
        // must not cancel retries between setting and sending the offer.
        _restartOfferSdp = sdp;
        try {
          await pc.setLocalDescription(offer);
        } catch (_) {
          if (current()) _restartOfferSdp = null;
          rethrow;
        }
        if (!current()) return;
        _lastIceOfferAt = DateTime.now();
        _sendSignal({'kind': 'offer', 'sdp': sdp});
        _resendRecoveryCandidates();
      },
      expired: () {
        if (_current(epoch) && _pc == pc) {
          _fail('The connection dropped. Call again when ready.');
        }
      },
    );
  }

  void _armTimeout(Duration duration, String message) {
    _phaseTimeout?.cancel();
    final epoch = _epoch;
    _phaseTimeout = Timer(duration, () {
      if (_current(epoch)) _fail(message);
    });
  }

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  void _fail(String message) {
    endCall();
    _notice(message);
  }

  void endCall() {
    if (_phase == PairzeeCallPhase.idle) return;
    // Do not buffer a stale end request into the next call on reconnect.
    final socket = _app.socket;
    if (socket?.connected == true) socket!.emit('call:end');
    _reset();
  }

  void _release() {
    _ringback.stop();
    _reconnectingTone.stop();
    _callScope = null;
    _serverCallId = null;
    _holdSocketOnline = false;
    _remoteSystemHold = false;
    _activeCall.stop();
    final screenShare = _screenShare;
    _screenShare = null;
    if (screenShare != null) unawaited(screenShare.close());
    final incomingId = _incomingCallId;
    _incomingCallId = null;
    if (incomingId != null) unawaited(NativeCallBridge.dismiss(incomingId));
    _epoch++;
    _signals?.close();
    _signals = null;
    _phaseTimeout?.cancel();
    _recovery.stop();
    _restartOfferSdp = _lastRemoteOfferSdp = _lastRemoteAnswerSdp = null;
    _lastLocalAnswerSdp = null;
    _lastIceOfferAt = null;
    _restartCandidates.clear();
    _clock?.cancel();
    _clock = null;
    _remoteDescription = false;
    _candidates.clear();
    final local = _localStream, remote = _remoteStream, pc = _pc;
    final localRenderer = _localRenderer, remoteRenderer = _remoteRenderer;
    _localStream = _remoteStream = null;
    _pc = null;
    _remoteAudioStats = null;
    _partnerMic = true;
    _localRenderer = _remoteRenderer = null;
    _remoteFirstFrame = _remoteVideoReady = false;
    if (pc != null) unawaited(_closePeer(pc));
    if (local != null) unawaited(_disposeStream(local, stop: true));
    if (remote != null) unawaited(_disposeStream(remote, stop: false));
    if (localRenderer != null) unawaited(_disposeRenderer(localRenderer));
    if (remoteRenderer != null) unawaited(_disposeRenderer(remoteRenderer));
  }

  void _reset() {
    _release();
    if (mounted) {
      setState(() {
        _phase = PairzeeCallPhase.idle;
        _connectedAt = null;
        _minimized = false;
      });
    }
  }

  Future<void> _closePeer(RTCPeerConnection pc) async {
    try {
      await pc.close();
    } catch (_) {}
    try {
      await pc.dispose();
    } catch (_) {}
  }

  Future<void> _disposeStream(MediaStream stream, {required bool stop}) async {
    if (stop) {
      for (final track in stream.getTracks()) {
        try {
          await track.stop();
        } catch (_) {}
      }
    }
    try {
      await stream.dispose();
    } catch (_) {}
  }

  Future<void> _disposeRenderer(RTCVideoRenderer renderer) async {
    try {
      await renderer.dispose();
    } catch (_) {}
  }

  void _installScreenShare(
    RTCRtpSender sender,
    MediaStreamTrack cameraTrack,
    int epoch,
    RTCPeerConnection peer,
  ) {
    _screenShare = ScreenShareSession<MediaStream>(
      capture: (id) async {
        final display = await navigator.mediaDevices.getDisplayMedia({
          'video': true,
          'audio': false,
          'pairzeeCaptureId': id,
        });
        if (display.getVideoTracks().length != 1 ||
            display.getAudioTracks().isNotEmpty) {
          await _disposeStream(display, stop: true);
          throw StateError('Expected one Android screen video track');
        }
        return display;
      },
      cancelCapture: (id) async {
        await _screenCapture.invokeMethod<void>('cancel', id);
      },
      send: (display) async {
        if (!_current(epoch) || _pc != peer) {
          throw StateError('Screen share belongs to an ended call');
        }
        final track = display == null
            ? cameraTrack
            : display.getVideoTracks().single;
        await sender.replaceTrack(track);
      },
      release: (display) => _disposeStream(display, stop: true),
      changed: (_) {
        if (!mounted || !_current(epoch) || _pc != peer) return;
        setState(() {});
        _applyHoldTracks();
        _sendMedia();
      },
      failed: () {
        if (_current(epoch) && _pc == peer) {
          _notice('Screen sharing did not start. Your camera is unchanged.');
        }
      },
    );
  }

  void _toggleScreenShare() {
    final share = _screenShare;
    if (share == null || _onHold) return;
    if (share.isSharing) {
      unawaited(share.end());
    } else if (_phase == PairzeeCallPhase.active) {
      unawaited(share.begin());
    }
  }

  Future<void> _routeAudio(bool speaker) async {
    try {
      await Helper.setSpeakerphoneOn(speaker);
    } catch (_) {}
  }

  void _sendMedia() => _app.socket?.emit('call:media', {
        'audio': _mic,
        'video': _camera || _screenShare?.isSharing == true,
      });

  void _localHoldChanged() {
    if (!mounted || _callScope == null) return;
    setState(() {});
    _applyHoldTracks();
    _sendHold();
  }

  void _applyHoldTracks() {
    _localStream?.getAudioTracks().forEach((track) => track.enabled = _mic && !_onHold);
    final share = _screenShare;
    if (_onHold &&
        (share?.phase == ScreenSharePhase.requesting ||
            share?.phase == ScreenSharePhase.sharing)) {
      unawaited(share!.end());
    }
    _localStream?.getVideoTracks().forEach(
          (track) => track.enabled =
              _camera && !_onHold && share?.isSharing != true,
        );
  }

  void _sendHold() {
    final id = _serverCallId;
    final socket = _app.socket;
    if (id == null || socket?.connected != true ||
        _phase == PairzeeCallPhase.incoming ||
        _phase == PairzeeCallPhase.outgoing ||
        _phase == PairzeeCallPhase.idle) {
      return;
    }
    socket!.emit('call:hold', {
      'callId': id,
      'systemHold': _activeCall.systemHold.value,
    });
  }

  Widget _withHoldMessage(Widget child) {
    if (!_onHold) return child;
    final local = _activeCall.systemHold.value;
    final c = PairzeeColors.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        Positioned(
          left: 16,
          right: 16,
          top: MediaQuery.paddingOf(context).top + 112,
          child: Center(
            child: Semantics(
              liveRegion: true,
              child: Material(
                color: c.glassSolid,
                borderRadius: BorderRadius.circular(18),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Text(
                    local
                        ? 'Pairzee is on hold while you’re on another call.'
                        : 'Your partner is on another call. Pairzee is on hold.',
                    style: TextStyle(color: c.ink),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _app.removeListener(_checkCallScope);
    _activeCall.pictureInPicture.removeListener(_pictureInPictureChanged);
    _activeCall.systemHold.removeListener(_localHoldChanged);
    _nativeLifecycle?.dispose();
    NativeCallBridge.setActionListener(null);
    for (final subscription in _listeners) {
      unawaited(subscription.cancel());
    }
    _release();
    _activeCall.dispose();
    super.dispose();
  }

  bool get _coversApp =>
      _activeCall.pictureInPicture.value ||
      (!_minimized && _phase != PairzeeCallPhase.idle);

  @override
  Widget build(BuildContext context) {
    final pip = widget.nativePictureInPicture;
    if (pip != null && pip.value != _activeCall.pictureInPicture.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.nativePictureInPicture == pip) {
          pip.value = _activeCall.pictureInPicture.value;
        }
      });
    }
    final obscuresWatch = widget.obscuresWatch;
    if (obscuresWatch != null && obscuresWatch.value != _coversApp) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.obscuresWatch == obscuresWatch) {
          obscuresWatch.value = _coversApp;
        }
      });
    }
    if (_phase == PairzeeCallPhase.idle) {
      // Keep the surface private while Android is processing stop/exit PiP.
      return _activeCall.pictureInPicture.value
          ? const Positioned.fill(child: ColoredBox(color: Colors.black))
          : const SizedBox.shrink();
    }
    final partner = _app.pair?.partner;
    final name = partner?.name ?? 'Your pair';
    final seconds = _connectedAt == null
        ? 0
        : DateTime.now().difference(_connectedAt!).inSeconds;
    final timer =
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    final partnerPhoto = partner?.photos.firstOrNull?.thumb;
    final remoteVideo = !_onHold &&
            _video &&
            _partnerCamera &&
            _remoteVideoReady &&
            _remoteRenderer != null
        ? RTCVideoView(
            _remoteRenderer!,
            objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
          )
        : null;
    if (_activeCall.pictureInPicture.value) {
      return Positioned.fill(
        child: CallPictureInPicture(
          video: _video,
          reconnecting: _phase == PairzeeCallPhase.reconnecting,
          preview: remoteVideo,
          onHold: _onHold,
        ),
      );
    }
    if (_minimized) {
      return Positioned.fill(
        child: CallBackHandler(
          onBack: _activeCall.canRequestBackground
              ? () => unawaited(_activeCall.requestBackground())
              : null,
          child: _withHoldMessage(PairzeeMinimizedCall(
            partnerName: name,
            photo: partnerPhoto,
            video: _video,
            status: _phase == PairzeeCallPhase.reconnecting
                ? 'Reconnecting…'
                : timer,
            preview: remoteVideo,
            onRestore: () => setState(() => _minimized = false),
          )),
        ),
      );
    }
    return Positioned.fill(
      child: CallBackHandler(
        onBack: _phase == PairzeeCallPhase.incoming ||
                _phase == PairzeeCallPhase.outgoing
            ? null
            : () => setState(() => _minimized = true),
        child: _withHoldMessage(PairzeeCallScreen(
          phase: _phase,
          incomingCallId: _incomingCallId,
          partnerName: name,
          photo: partnerPhoto,
          video: _video,
          elapsed: timer,
          remoteAudioStats: _partnerMic && !_onHold ? _remoteAudioStats : null,
          micOn: _mic,
          cameraOn: _camera,
          speakerOn: _speaker,
          screenSharing: _screenShare?.isSharing == true,
          screenShareBusy:
              _screenShare?.phase == ScreenSharePhase.requesting ||
                  _screenShare?.phase == ScreenSharePhase.stopping,
          onShareScreen: !_onHold &&
                  _screenShare != null &&
                  (_phase == PairzeeCallPhase.active ||
                      _screenShare!.isSharing)
              ? _toggleScreenShare
              : null,
          remoteVideo: remoteVideo,
          partnerCameraOn: _partnerCamera,
          localVideo: _onHold || _localRenderer == null
              ? null
              : RTCVideoView(_localRenderer!,
                  mirror: true,
                  objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
          onAccept: _accept,
          onEnd: endCall,
          onMinimize: () => setState(() => _minimized = true),
          onMute: () {
            setState(() => _mic = !_mic);
            _applyHoldTracks();
            _sendMedia();
          },
          onCamera: () {
            setState(() => _camera = !_camera);
            _applyHoldTracks();
            _sendMedia();
          },
          onSwitchCamera: () async {
            final track = _localStream?.getVideoTracks().firstOrNull;
            if (track == null) return;
            try {
              await Helper.switchCamera(track);
            } catch (_) {
              _notice('Could not switch the camera.');
            }
          },
          onSpeaker: () {
            setState(() => _speaker = !_speaker);
            unawaited(_routeAudio(_speaker));
          },
        )),
      ),
    );
  }
}
