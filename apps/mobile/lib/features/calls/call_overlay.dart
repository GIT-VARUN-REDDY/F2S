import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../theme/pairzee_theme.dart';

class CallOverlay extends StatefulWidget {
  const CallOverlay({super.key, required this.appState});
  final AppState appState;

  @override
  State<CallOverlay> createState() => CallOverlayState();
}

class CallOverlayState extends State<CallOverlay> {
  String _phase = 'idle'; // idle | calling | ringing | connecting | active
  String _mode = 'video'; // audio | video
  bool _micOn = true;
  bool _camOn = true;
  bool _speakerOn = true;
  bool _minimized = false;
  Offset _pipOffset = const Offset(16, 80);

  RTCPeerConnection? _pc;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  final RTCVideoRenderer _localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer _remoteRenderer = RTCVideoRenderer();
  final List<RTCIceCandidate> _pendingCandidates = [];
  bool _remoteDescSet = false;

  StreamSubscription? _sIn, _sAcc, _sEnd, _sSig, _sMedia;
  Timer? _clockTimer;
  int _seconds = 0;

  @override
  void initState() {
    super.initState();
    _initRenderers();
    _sIn = widget.appState.onCallIncoming.listen((raw) {
      if (_phase != 'idle') return;
      setState(() {
        _phase = 'ringing';
        _mode = (raw['mode'] as String?) ?? 'video';
        _minimized = false;
      });
    });
    _sAcc = widget.appState.onCallAccepted.listen((_) async {
      await _startWebRtc(isCaller: true);
    });
    _sEnd = widget.appState.onCallEnded.listen((_) => _cleanup());
    _sSig = widget.appState.onCallSignal.listen(_handleSignal);
    _sMedia = widget.appState.onCallMedia.listen((raw) {
      // Reflected in remote video visibility automatically.
    });
  }

  Future<void> _initRenderers() async {
    await _localRenderer.initialize();
    await _remoteRenderer.initialize();
  }

  @override
  void dispose() {
    _sIn?.cancel();
    _sAcc?.cancel();
    _sEnd?.cancel();
    _sSig?.cancel();
    _sMedia?.cancel();
    _cleanupSync();
    _localRenderer.dispose();
    _remoteRenderer.dispose();
    super.dispose();
  }

  void startCall(String mode) {
    final sock = widget.appState.socket;
    if (sock == null || _phase != 'idle') return;
    setState(() {
      _mode = mode;
      _phase = 'calling';
      _minimized = false;
      _micOn = true;
      _camOn = mode == 'video';
    });
    sock.emitWithAck('call:invite', {'mode': mode}, ack: (resp) {
      if (resp is Map && resp['ok'] == false && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${resp['error'] ?? 'Could not start call'}')));
        _cleanup();
      }
    });
  }

  Future<void> _acceptCall() async {
    widget.appState.socket?.emitWithAck('call:accept', null, ack: (resp) async {
      if (resp is Map && resp['ok'] == true) {
        await _startWebRtc(isCaller: false);
      }
    });
  }

  Future<void> _startWebRtc({required bool isCaller}) async {
    setState(() => _phase = 'connecting');
    try {
      final ice = await ApiClient.iceServers();
      final pc = await createPeerConnection({'iceServers': ice});
      _pc = pc;
      _remoteDescSet = false;
      _pendingCandidates.clear();

      final stream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': _mode == 'video'
            ? {'facingMode': 'user', 'width': {'ideal': 720}, 'height': {'ideal': 1280}}
            : false,
      });
      _localStream = stream;
      _localRenderer.srcObject = stream;
      for (final t in stream.getTracks()) {
        await pc.addTrack(t, stream);
      }

      pc.onTrack = (ev) {
        if (ev.streams.isNotEmpty) {
          _remoteStream = ev.streams.first;
          _remoteRenderer.srcObject = _remoteStream;
          if (mounted) setState(() {});
        }
      };

      pc.onIceCandidate = (cand) {
        widget.appState.socket?.emit('call:signal', {
          'kind': 'candidate',
          'candidate': {
            'candidate': cand.candidate,
            'sdpMid': cand.sdpMid,
            'sdpMLineIndex': cand.sdpMLineIndex,
          },
        });
      };

      pc.onIceConnectionState = (state) {
        if (state == RTCIceConnectionState.RTCIceConnectionStateConnected && mounted) {
          setState(() => _phase = 'active');
          _clockTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
            if (mounted) setState(() => _seconds += 1);
          });
        } else if (state == RTCIceConnectionState.RTCIceConnectionStateFailed) {
          if (isCaller) pc.restartIce();
        }
      };

      await Helper.setSpeakerphoneOn(_mode == 'video');
      _speakerOn = _mode == 'video';

      if (isCaller) {
        final offer = await pc.createOffer();
        await pc.setLocalDescription(offer);
        widget.appState.socket?.emit('call:signal', {'kind': 'offer', 'sdp': offer.sdp});
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Call error: $e')));
      endCall();
    }
  }

  Future<void> _handleSignal(Map<String, dynamic> sig) async {
    final pc = _pc;
    final kind = sig['kind'];
    if (pc == null) return;
    if (kind == 'offer') {
      await pc.setRemoteDescription(RTCSessionDescription(sig['sdp'] as String?, 'offer'));
      _remoteDescSet = true;
      for (final c in _pendingCandidates) {
        await pc.addCandidate(c);
      }
      _pendingCandidates.clear();
      final ans = await pc.createAnswer();
      await pc.setLocalDescription(ans);
      widget.appState.socket?.emit('call:signal', {'kind': 'answer', 'sdp': ans.sdp});
    } else if (kind == 'answer') {
      await pc.setRemoteDescription(RTCSessionDescription(sig['sdp'] as String?, 'answer'));
      _remoteDescSet = true;
      for (final c in _pendingCandidates) {
        await pc.addCandidate(c);
      }
      _pendingCandidates.clear();
    } else if (kind == 'candidate') {
      final raw = sig['candidate'] as Map<String, dynamic>;
      final cand = RTCIceCandidate(
        raw['candidate'] as String?,
        raw['sdpMid'] as String?,
        (raw['sdpMLineIndex'] as num?)?.toInt(),
      );
      if (_remoteDescSet) {
        await pc.addCandidate(cand);
      } else {
        _pendingCandidates.add(cand);
      }
    }
  }

  void endCall() {
    widget.appState.socket?.emit('call:end');
    _cleanup();
  }

  void _cleanupSync() {
    _clockTimer?.cancel();
    _clockTimer = null;
    _localStream?.getTracks().forEach((t) => t.stop());
    _localStream?.dispose();
    _localStream = null;
    _remoteStream?.dispose();
    _remoteStream = null;
    _pc?.close();
    _pc = null;
    _localRenderer.srcObject = null;
    _remoteRenderer.srcObject = null;
  }

  void _cleanup() {
    _cleanupSync();
    if (mounted) {
      setState(() {
        _phase = 'idle';
        _seconds = 0;
        _minimized = false;
      });
    }
  }

  void _toggleMic() {
    _micOn = !_micOn;
    _localStream?.getAudioTracks().forEach((t) => t.enabled = _micOn);
    widget.appState.socket?.emit('call:media', {'audio': _micOn, 'video': _camOn});
    setState(() {});
  }

  void _toggleCam() {
    _camOn = !_camOn;
    _localStream?.getVideoTracks().forEach((t) => t.enabled = _camOn);
    widget.appState.socket?.emit('call:media', {'audio': _micOn, 'video': _camOn});
    setState(() {});
  }

  Future<void> _flipCamera() async {
    final tracks = _localStream?.getVideoTracks() ?? [];
    if (tracks.isNotEmpty) {
      await Helper.switchCamera(tracks.first);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_phase == 'idle') return const SizedBox.shrink();
    final c = PairzeeColors.of(context);
    final partnerName = widget.appState.pair?.partner.name ?? 'Your pair';
    final mm = (_seconds ~/ 60).toString().padLeft(2, '0');
    final ss = (_seconds % 60).toString().padLeft(2, '0');

    if (_minimized) {
      return Positioned(
        top: 66,
        right: 12,
        child: LiquidGlassCard(
          solid: true,
          radius: 99,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          onTap: () => setState(() => _minimized = false),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(_mode == 'video' ? Icons.videocam_rounded : Icons.call_rounded, color: c.ok, size: 18),
              const SizedBox(width: 8),
              Text('$partnerName • $mm:$ss', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(width: 8),
              GestureDetector(onTap: endCall, child: Icon(Icons.call_end_rounded, color: c.danger, size: 18)),
            ],
          ),
        ),
      );
    }

    if (_phase == 'ringing') {
      return Positioned.fill(
        child: Container(
          color: Colors.black87,
          child: SafeArea(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AvatarBadge(name: partnerName, photoUrl: widget.appState.pair?.partner.photos.firstOrNull?.thumb, size: 96),
                const SizedBox(height: 18),
                Text(partnerName, style: Theme.of(context).textTheme.headlineLarge?.copyWith(color: Colors.white)),
                const SizedBox(height: 6),
                Text('Incoming ${_mode == 'video' ? 'video' : 'voice'} call...', style: const TextStyle(color: Colors.white70)),
                const SizedBox(height: 40),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FloatingActionButton.large(
                      heroTag: 'call-dec',
                      backgroundColor: c.danger,
                      onPressed: endCall,
                      child: const Icon(Icons.call_end_rounded, color: Colors.white),
                    ),
                    const SizedBox(width: 36),
                    FloatingActionButton.large(
                      heroTag: 'call-acc',
                      backgroundColor: c.ok,
                      onPressed: _acceptCall,
                      child: Icon(_mode == 'video' ? Icons.videocam_rounded : Icons.call_rounded, color: Colors.black),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Positioned.fill(
      child: Material(
        color: const Color(0xFF060512),
        child: Stack(
          children: [
            if (_mode == 'video' && _remoteStream != null)
              Positioned.fill(child: RTCVideoView(_remoteRenderer, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover))
            else
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AvatarBadge(name: partnerName, photoUrl: widget.appState.pair?.partner.photos.firstOrNull?.thumb, size: 108),
                    const SizedBox(height: 16),
                    Text(partnerName, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Text(_phase == 'active' ? '$mm:$ss' : 'Connecting...', style: const TextStyle(color: Colors.white70)),
                  ],
                ),
              ),
            if (_mode == 'video' && _localStream != null)
              Positioned(
                left: _pipOffset.dx,
                top: _pipOffset.dy,
                child: GestureDetector(
                  onPanUpdate: (d) => setState(() => _pipOffset += d.delta),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      width: 108,
                      height: 148,
                      decoration: BoxDecoration(border: Border.all(color: Colors.white30, width: 1.5), borderRadius: BorderRadius.circular(16)),
                      child: RTCVideoView(_localRenderer, mirror: true, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
                    ),
                  ),
                ),
              ),
            Positioned(
              top: MediaQuery.of(context).padding.top + 12,
              right: 14,
              child: IconButton.filledTonal(
                onPressed: () => setState(() => _minimized = true),
                icon: const Icon(Icons.close_fullscreen_rounded),
              ),
            ),
            Positioned(
              left: 20,
              right: 20,
              bottom: MediaQuery.of(context).padding.bottom + 24,
              child: LiquidGlassCard(
                radius: 99,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      onPressed: _toggleMic,
                      icon: Icon(_micOn ? Icons.mic_rounded : Icons.mic_off_rounded, color: _micOn ? Colors.white : c.danger),
                    ),
                    if (_mode == 'video') ...[
                      IconButton(
                        onPressed: _toggleCam,
                        icon: Icon(_camOn ? Icons.videocam_rounded : Icons.videocam_off_rounded, color: _camOn ? Colors.white : c.danger),
                      ),
                      IconButton(
                        onPressed: _flipCamera,
                        icon: const Icon(Icons.flip_camera_android_rounded, color: Colors.white),
                      ),
                    ],
                    IconButton(
                      onPressed: () async {
                        _speakerOn = !_speakerOn;
                        await Helper.setSpeakerphoneOn(_speakerOn);
                        setState(() {});
                      },
                      icon: Icon(_speakerOn ? Icons.volume_up_rounded : Icons.hearing_rounded, color: Colors.white),
                    ),
                    IconButton.filled(
                      style: IconButton.styleFrom(backgroundColor: c.danger),
                      onPressed: endCall,
                      icon: const Icon(Icons.call_end_rounded, color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

