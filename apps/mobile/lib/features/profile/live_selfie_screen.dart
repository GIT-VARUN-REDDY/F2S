import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

import '../../core/api_client.dart';
import 'live_pose_hold.dart';

/// The verification captures never use the profile uploader or photo gallery.
class LiveSelfieScreen extends StatefulWidget {
  const LiveSelfieScreen({super.key, this.onStart, this.onSubmit, this.loadStatus = ApiClient.liveSelfieStatus, this.onBackgroundSubmit})
    : assert((onStart == null) == (onSubmit == null && onBackgroundSubmit == null));

  final Future<({String id, int direction})> Function(
    String digest,
    CancelTokenSource cancel,
  )?
  onStart;
  final Future<Object> Function(
    String id,
    Uint8List first,
    Uint8List second,
    CancelTokenSource cancel,
  )?
  onSubmit;

  final Future<SelfieStatus> Function(CancelTokenSource, {String? id}) loadStatus;
  final Future<SelfieStatus> Function(String, Uint8List, Uint8List, CancelTokenSource)? onBackgroundSubmit;
  bool get supportsBackgroundResult => onSubmit == null || onBackgroundSubmit != null;

  @override
  State<LiveSelfieScreen> createState() => _LiveSelfieScreenState();
}

enum _Step { consent, front, turning, verified }

class _LiveSelfieScreenState extends State<LiveSelfieScreen>
    with WidgetsBindingObserver {
  CameraController? _camera;
  _Step _step = _Step.consent;
  bool _busy = false;
  int _epoch = 0;
  String? _challenge;
  int _direction = 0;
  double _neutral = 0;
  final _hold = LivePoseHold();
  final _clock = Stopwatch()..start();
  final _pose = const MethodChannel('app.pairzee/selfie_pose');
  int _lastFrameMs = -1000;
  bool _analyzing = false;
  bool _decodingPreview = false;
  bool _submitting = false;
  int _lastPreviewMs = -1000;
  int? _previewReadyMs;
  Timer? _previewDeadline;
  ui.Image? _preview;
  Timer? _deadline;
  String _hint = 'Center your face in the frame.';
  Uint8List? _front;
  String? _error;
  Object? _verified;
  String? _prepared;
  String _starting = 'Checking your main photo…';
  CancelTokenSource? _submission;
  CancelTokenSource? _statusRequest;
  Timer? _statusTimer;
  SelfieStatus? _processing;
  bool _reading = false;
  String? _statusError;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.supportsBackgroundResult) unawaited(_readStatus());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      if (!_submitting && widget.supportsBackgroundResult &&
          (_processing != null || _step == _Step.consent)) {
        unawaited(_readStatus(id: _processing?.id));
      }
      return;
    }
    _statusTimer?.cancel();
    if (!_submitting && _processing == null &&
        (_step == _Step.front || _step == _Step.turning)) {
      _reset('The camera session ended. Start again when ready.');
    }
  }

  void _pollStatus() {
    _statusTimer?.cancel();
    if (!_foreground || _processing == null) return;
    _statusTimer = Timer(const Duration(seconds: 5), () {
      unawaited(_readStatus(id: _processing?.id));
    });
  }

  bool _applyStatus(SelfieStatus status) {
    switch (status.state) {
      case 'verified':
        if (status.user == null) return false;
        setState(() {
          _processing = null;
          _verified = status.user;
          _step = _Step.verified;
          _busy = false;
        });
        return true;
      case 'pending':
        if (status.id == null || status.deadline == null) return false;
        setState(() {
          _processing = status;
          _busy = false;
        });
        _pollStatus();
        return true;
      case 'rejected':
      case 'retry':
        setState(() {
          _processing = null;
          _step = _Step.consent;
          _busy = false;
          _error = status.message ?? 'No result was available. Start a new check.';
        });
        return true;
      default:
        if (_processing != null) {
          setState(() {
            _processing = null;
            _step = _Step.consent;
            _error = 'That check is no longer available for this photo. Start a new check.';
          });
        }
        return false;
    }
  }

  Future<void> _readStatus({String? id}) async {
    if (_reading || _submitting || (_busy && _processing == null)) return;
    final epoch = _epoch;
    final cancel = _statusRequest = CancelTokenSource();
    setState(() {
      _reading = true;
      _statusError = null;
    });
    try {
      final result = await widget.loadStatus(cancel, id: id)
          .timeout(const Duration(seconds: 10), onTimeout: () {
        cancel.cancel();
        throw TimeoutException('Selfie status unavailable');
      });
      if (mounted && epoch == _epoch) _applyStatus(result);
    } catch (error) {
      if (!mounted || epoch != _epoch) return;
      if (error is! ApiError || error.statusCode != 404) {
        setState(() => _statusError = 'Couldn’t reach Pairzee. Check your connection and try again.');
      }
      final expectedBy = _processing?.deadline;
      if (expectedBy == null || DateTime.now().isBefore(expectedBy)) {
        _pollStatus();
      } else {
        setState(() => _statusError =
            'Couldn’t confirm the result. Reconnect and tap Check status. This isn’t a rejection.');
      }
    } finally {
      if (identical(_statusRequest, cancel)) _statusRequest = null;
      if (mounted && epoch == _epoch) setState(() => _reading = false);
    }
  }

  Future<SelfieStatus> _sendAndRecover(String id, Uint8List first, Uint8List second,
      CancelTokenSource submission) async {
    try {
      return await (widget.onBackgroundSubmit ?? ApiClient.submitBackgroundSelfie)(id, first, second, submission)
          .timeout(const Duration(seconds: 30), onTimeout: () {
        submission.cancel();
        throw ApiError('Couldn’t confirm the upload. Open verification to check its status.');
      });
    } catch (error) {
      if (!mounted) rethrow;
      final cancel = _statusRequest = CancelTokenSource();
      try {
        final acknowledged = await widget.loadStatus(cancel, id: id)
            .timeout(const Duration(seconds: 10));
        if (acknowledged.state != 'none') return acknowledged;
      } catch (_) {
        // No acknowledgement: never display a running verification.
      } finally {
        cancel.cancel();
        if (identical(_statusRequest, cancel)) _statusRequest = null;
      }
      if (error is ApiError) rethrow;
      throw ApiError('Couldn’t confirm the upload. Check your connection and try again.');
    }
  }

  void _wipe() {
    final front = _front;
    front?.fillRange(0, front.length, 0);
    _front = null;
  }

  void _clearPreview() {
    _previewDeadline?.cancel();
    _previewReadyMs = null;
    final old = _preview;
    _preview = null;
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  void _reset(String? message) {
    ++_epoch;
    _deadline?.cancel();
    _submission?.cancel();
    _statusTimer?.cancel();
    _statusRequest?.cancel();
    _reading = false;
    _processing = null;
    _analyzing = false;
    _submitting = false;
    _clearPreview();
    final camera = _camera;
    _camera = null;
    if (camera != null) unawaited(camera.dispose().catchError((Object _) {}));
    _wipe();
    _challenge = null;
    _prepared = null;
    if (mounted) {
      setState(() {
        _busy = false;
        _step = _Step.consent;
        _error = message;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _statusTimer?.cancel();
    _statusRequest?.cancel();
    _previewDeadline?.cancel();
    _preview?.dispose();
    _preview = null;
    ++_epoch;
    _deadline?.cancel();
    _submission?.cancel();
    final camera = _camera;
    if (camera != null) unawaited(camera.dispose().catchError((Object _) {}));
    _wipe();
    super.dispose();
  }

  Future<void> _start() async {
    final epoch = ++_epoch;
    setState(() {
      _busy = true;
      _error = null;
    });
    _hold.clear();
    _direction = 0;
    _neutral = 0;
    _hint = 'Center your face in the frame.';
    CameraController? pending;
    final preparation = _submission = CancelTokenSource();
    try {
      if (widget.onStart == null) {
        setState(() => _starting = 'Checking your main photo…');
        final reference = await ApiClient.prepareLiveSelfie(preparation);
        if (epoch != _epoch || !mounted) return;
        _prepared = reference;
      }
      setState(() => _starting = 'Opening camera…');
      final cameras = await availableCameras().timeout(const Duration(seconds: 6));
      final front = cameras
          .where((c) => c.lensDirection == CameraLensDirection.front)
          .firstOrNull;
      if (front == null) {
        throw const FormatException('No front camera available.');
      }
      if (epoch != _epoch || !mounted) return;
      pending = CameraController(
        front,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await pending.initialize().timeout(const Duration(seconds: 8));
      await pending.lockCaptureOrientation(DeviceOrientation.portraitUp).timeout(const Duration(seconds: 3));
      if (epoch != _epoch || !mounted) return;
      _camera = pending;
      pending = null;
      final camera = _camera!;
      await camera.startImageStream((frame) {
        if (!mounted || epoch != _epoch || _step == _Step.consent || _submitting) {
          return;
        }
        final rotation = camera.description.sensorOrientation;
        final ready = _previewReadyMs;
        if (Platform.isAndroid) {
          unawaited(_refreshPreview(frame, rotation, epoch));
        }
        if (!_busy && !_analyzing &&
            (!Platform.isAndroid || (ready != null && _clock.elapsedMilliseconds - ready >= 350))) {
          unawaited(_analyze(frame, rotation, epoch));
        }
      }).timeout(const Duration(seconds: 5));
      if (epoch != _epoch || !mounted) return;
      setState(() {
        _step = _Step.front;
        _busy = false;
      });
      if (Platform.isAndroid) {
        _previewDeadline = Timer(const Duration(seconds: 5), () {
          if (mounted && epoch == _epoch && _preview == null) {
            _reset('The camera didn’t show a live preview. Close other apps using it and try again.');
          }
        });
      } else {
        _timeStep(epoch);
      }
    } on TimeoutException {
      if (mounted && epoch == _epoch) {
        _reset('The camera didn’t open in time. Close other apps using it and try again.');
      }
    } on ApiError catch (e) {
      if (epoch == _epoch) _reset(e.message);
    } on CameraException catch (e) {
      if (epoch == _epoch) {
        _reset(
          e.code.startsWith('CameraAccess')
              ? 'Allow Pairzee to use the camera in Android settings, then try again.'
              : 'Couldn’t open the camera. Try again.',
        );
      }
    } catch (_) {
      if (epoch == _epoch) _reset('A working front camera is required.');
    } finally {
      if (identical(_submission, preparation)) _submission = null;
      if (pending != null) {
        unawaited(pending.dispose().catchError((Object _) {}));
      }
    }
  }

  // The local guide renders the same Android stream as pose detection,
  // not a separate camera texture. Preview pixels are never uploaded.
  Future<void> _refreshPreview(CameraImage frame, int rotation, int epoch) async {
    final now = _clock.elapsedMilliseconds;
    if (_decodingPreview || now - _lastPreviewMs < 75) return;
    _decodingPreview = true;
    _lastPreviewMs = now;
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? decoded;
    Uint8List? pixels;
    try {
      final preview = buildSelfiePreview(frame, rotation);
      pixels = preview.pixels;
      buffer = await ui.ImmutableBuffer.fromUint8List(pixels);
      descriptor = ui.ImageDescriptor.raw(buffer, width: preview.width,
        height: preview.height, pixelFormat: ui.PixelFormat.rgba8888);
      codec = await descriptor.instantiateCodec();
      decoded = (await codec.getNextFrame()).image;
      if (!mounted || epoch != _epoch || _submitting) return;
      final old = _preview;
      final first = _previewReadyMs == null;
      setState(() {
        _preview = decoded;
        _previewReadyMs ??= _clock.elapsedMilliseconds;
      });
      decoded = null;
      if (old != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      }
      if (first) {
        _previewDeadline?.cancel();
        _timeStep(epoch);
      }
    } catch (_) {
      // The initial preview timer handles a stream without a valid frame.
    } finally {
      decoded?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
      pixels?.fillRange(0, pixels.length, 0);
      _decodingPreview = false;
    }
  }

  void _timeStep(int epoch) {
    _deadline?.cancel();
    _deadline = Timer(const Duration(seconds: 35), () {
      if (mounted && epoch == _epoch) {
        _reset('No steady pose detected. Try again with your face centered.');
      }
    });
  }

  void _showHint(String hint) {
    if (_hint != hint) setState(() => _hint = hint);
  }

  Future<void> _analyze(CameraImage frame, int rotation, int epoch) async {
    final now = _clock.elapsedMilliseconds;
    if (now - _lastFrameMs < 135) return;
    _lastFrameMs = now;
    _analyzing = true;
    Uint8List? pixels;
    Uint8List? capture;
    try {
      pixels = _packNv21(frame);
      final args = <String, Object>{
        'bytes': pixels,
        'width': frame.width,
        'height': frame.height,
        'rotation': rotation,
      };
      final pose = await _pose.invokeMethod<double>('pose', args);
      if (!mounted || epoch != _epoch) return;
      final ready = LivePoseHold.qualifies(
        pose,
        direction: _direction,
        neutral: _neutral,
      );
      final held = _hold.observe(ready, now);
      _showHint(
        pose == null
            ? 'Keep one whole face inside the frame.'
            : ready
            ? 'Hold still…'
            : _direction == 0
            ? 'Look straight ahead.'
            : (pose - _neutral) * _direction < -.09
            ? 'Turn the other way.'
            : pose.abs() > .36
            ? 'Turn back slightly. Keep both eyes visible.'
            : 'Keep turning slowly.',
      );
      if (!held || pose == null) return;
      _deadline?.cancel();
      setState(() {
        _busy = true;
        _hint = _step == _Step.front
            ? 'First frame captured.'
            : 'Turn detected. Preparing the final frame…';
      });
      var frameTimedOut = false;
      capture = await _pose.invokeMethod<Uint8List>('jpeg', args).then((value) {
        if (frameTimedOut && value != null) value.fillRange(0, value.length, 0);
        return value;
      }).timeout(const Duration(seconds: 8), onTimeout: () {
        frameTimedOut = true;
        throw ApiError('The camera couldn’t save the frame in time. Restart and try again.');
      });
      if (!mounted || epoch != _epoch) return;
      if (capture == null || capture.isEmpty) {
        _reset('Couldn’t capture the camera frame. Try again.');
        return;
      }
      await _verifyFrame(capture, pose, epoch);
      if (identical(capture, _front)) capture = null;
    } on ApiError catch (e) {
      if (mounted && epoch == _epoch) _reset(e.message);
    } on PlatformException {
      if (mounted && epoch == _epoch) {
        _reset(
          'Live camera detection didn’t start. Reopen the camera and try again.',
        );
      }
    } catch (_) {
      if (mounted && epoch == _epoch) {
        _reset('Couldn’t finish the camera check. Try again.');
      }
    } finally {
      capture?.fillRange(0, capture.length, 0);
      pixels?.fillRange(0, pixels.length, 0);
      if (epoch == _epoch) _analyzing = false;
    }
  }

  Future<void> _verifyFrame(Uint8List captured, double pose, int epoch) async {
    final submission = _submission = CancelTokenSource();
    try {
      if (_step == _Step.front) {
        final digest = sha256.convert(captured).toString();
        final custom = widget.onStart;
        final challenge = custom == null
            ? await ApiClient.startLiveSelfie(digest, submission, reference: _prepared)
            : await custom(digest, submission);
        if (!mounted || epoch != _epoch) return;
        _front = captured;
        _neutral = pose;
        _challenge = challenge.id;
        _hold.clear();
        setState(() {
          _direction = challenge.direction;
          _step = _Step.turning;
          _busy = false;
          _hint = 'Turn slowly. Capture is automatic.';
        });
        _timeStep(epoch);
      } else {
        final camera = _camera;
        // The accepted frames are already copied. CameraX teardown must not
        // block submission; _busy prevents new frames from being analyzed.
        if (!mounted || epoch != _epoch) return;
        setState(() {
          _submitting = true;
          _hint = 'Sending your live captures for comparison…';
          _camera = null;
          _clearPreview();
        });
        if (camera != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            unawaited(camera.dispose().catchError((Object _) {}));
          });
        }

        final custom = widget.onSubmit;
        if (widget.supportsBackgroundResult) {
          final status = await _sendAndRecover(_challenge!, _front!, captured, submission);
          if (!mounted || epoch != _epoch) return;
          _wipe();
          setState(() => _submitting = false);
          if (!_applyStatus(status)) {
            _reset('Pairzee didn’t confirm the check. Start again when ready.');
          }
          return;
        }
        final verified = await custom!(
          _challenge!,
          _front!,
          captured,
          submission,
        ).timeout(const Duration(seconds: 45), onTimeout: () {
          submission.cancel();
          throw ApiError('The photo comparison timed out. Check your connection and restart.');
        });
        if (mounted && epoch == _epoch) {
          _submitting = false;
          _wipe();
          setState(() {
            _verified = verified;
            _step = _Step.verified;
            _busy = false;
          });
        }
      }
    } finally {
      if (identical(_submission, submission)) _submission = null;
    }
  }

  // CameraX supplies Y/U/V planes; Android devices may pad rows and interleave
  // chroma. Repack exactly once, without ever mirroring the evidence frame.
  static Uint8List _packNv21(CameraImage frame) {
    final w = frame.width, h = frame.height, planes = frame.planes;
    if (planes.length != 3 || w.isOdd || h.isOdd || w > 1280 || h > 1280) {
      throw const FormatException('Unsupported camera format');
    }
    final packed = Uint8List(w * h * 3 ~/ 2);
    try {
      final y = planes[0], u = planes[1], v = planes[2];
      final yPixel = y.bytesPerPixel ?? 1;
      final uPixel = u.bytesPerPixel ?? 1, vPixel = v.bytesPerPixel ?? 1;
      for (var row = 0; row < h; row++) {
        if (yPixel == 1) {
          packed.setRange(row * w, (row + 1) * w, y.bytes, row * y.bytesPerRow);
        } else {
          for (var col = 0; col < w; col++) {
            packed[row * w + col] = y.bytes[row * y.bytesPerRow + col * yPixel];
          }
        }
      }
      var out = w * h;
      for (var row = 0; row < h ~/ 2; row++) {
        for (var col = 0; col < w ~/ 2; col++) {
          packed[out++] = v.bytes[row * v.bytesPerRow + col * vPixel];
          packed[out++] = u.bytes[row * u.bytesPerRow + col * uPixel];
        }
      }
      return packed;
    } catch (_) {
      packed.fillRange(0, packed.length, 0);
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    final theme = Theme.of(context);

    if (_processing != null) {
      return Scaffold(
        backgroundColor: const Color(0xff190f23),
        body: SelfieStageSurface(child: SafeArea(
          child: Center(child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const SelfieStageArt(icon: Icons.hourglass_top_rounded, working: true),
                const SizedBox(height: 30),
                Text(_statusError == null ? 'Selfie check in progress' : 'Check status unavailable',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineMedium?.copyWith(color: Colors.white)),
                const SizedBox(height: 12),
                const Text('You can leave now. Return to Discover to check your result. A check can take up to 10 minutes.',
                  textAlign: TextAlign.center, style: TextStyle(color: Color(0xfff7dce9))),
                if (_statusError case final error?) ...[
                  const SizedBox(height: 12),
                  Semantics(liveRegion: true, child: Text(error,
                    textAlign: TextAlign.center, style: const TextStyle(color: Colors.white))),
                ],
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('Done for now'),
                ),
                TextButton(
                  onPressed: _reading ? null : () => _readStatus(id: _processing?.id),
                  style: TextButton.styleFrom(foregroundColor: const Color(0xffffd4e9)),
                  child: const Text('Check status'),
                ),
              ]),
            ),
          )),
        )),
      );
    }
    if (_step == _Step.consent || _step == _Step.verified) {
      final verified = _step == _Step.verified;
      return Scaffold(
        appBar: AppBar(title: const Text('Verify your photo')),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SelfieStageArt(
                      icon: verified ? Icons.verified_rounded : Icons.face_retouching_natural_rounded,
                      working: _busy,
                    ),
                    const SizedBox(height: 24),
                    Text(verified ? 'Photo verified' : 'Show that your photo is you',
                        textAlign: TextAlign.center, style: theme.textTheme.headlineMedium),
                    const SizedBox(height: 12),
                    Text(
                      verified
                        ? 'Your live selfie matched your main profile photo.'
                        : 'Pairzee compares two live camera shots only to your main profile photo. '
                          'The shots stay private. A temporary comparison is held in memory only for this check. '
                          'The check doesn’t verify your name or age.',
                      textAlign: TextAlign.center,
                    ),
                    if (_error ?? _statusError case final error?) ...[
                      const SizedBox(height: 20),
                      Semantics(liveRegion: true, child: Card(
                        color: theme.colorScheme.errorContainer,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(error, style: TextStyle(color: theme.colorScheme.onErrorContainer)),
                        ),
                      )),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: verified ? () => Navigator.of(context).pop(_verified) : (_busy || _reading ? null : _start),
                      child: Text(verified ? 'Done' : _reading ? 'Checking for a saved result…' : _busy ? _starting : 'Agree and open camera'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    final turning = _step == _Step.turning;
    final left = _direction == 1;
    if (_submitting) {
      return Scaffold(
        body: SelfieStageSurface(
          child: SafeArea(
            child: LayoutBuilder(builder: (context, viewport) => SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: (viewport.maxHeight - 48).clamp(0.0, double.infinity).toDouble()),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const SelfieStageArt(icon: Icons.verified_user_outlined, working: true),
                  const SizedBox(height: 30),
                  const Text('LIVE CAPTURE COMPLETE', style: TextStyle(letterSpacing: 2.4, color: Color(0xfff5c4df))),
                  const SizedBox(height: 10),
                  Text('Checking your selfie', textAlign: TextAlign.center,
                    style: theme.textTheme.headlineMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  AnimatedSwitcher(
                    duration: selfieMotionDuration(context),
                    child: Semantics(
                      key: ValueKey(_hint),
                      liveRegion: true,
                      child: Text(_hint, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xfff7dce9))),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text('Camera off. You can lower your phone.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xffe0bcd3))),
                  const SizedBox(height: 24),
                  TextButton(
                    onPressed: () => _reset(widget.supportsBackgroundResult
                      ? 'Upload stopped here. If Pairzee received it, reopen Verify your photo to check.'
                      : 'Check cancelled. Start again when ready.'),
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    child: Text(widget.supportsBackgroundResult ? 'Stop waiting' : 'Cancel check'),
                  ),
                ]),
              ),
            )),
          ),
        ),
      );
    }
    final label = _busy
        ? (turning ? 'Checking your selfie' : 'First frame captured')
        : (turning ? (left ? 'Slowly turn left' : 'Slowly turn right') : 'Look straight ahead');
    return Scaffold(
      backgroundColor: const Color(0xff170f1d),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_preview case final live?)
            RawImage(image: live, fit: BoxFit.cover, filterQuality: FilterQuality.low)
          else if (!Platform.isAndroid && camera != null && camera.value.isInitialized)
            Center(child: CameraPreview(camera))
          else
            const SelfieStageSurface(child: Center(
              child: SelfieStageArt(icon: Icons.camera_alt_outlined, working: true),
            )),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter,
            stops: [0, .3, .54, 1],
            colors: [Color(0xdf170f1d), Color(0x11170f1d), Color(0x11170f1d), Color(0xff170f1d)],
          ))),
          SafeArea(
            child: LayoutBuilder(builder: (context, bounds) {
              final guide = (bounds.maxWidth * .62).clamp(96.0, 220.0).toDouble();
              return Column(
                children: [
                  Align(alignment: Alignment.centerLeft, child: IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.close, color: Colors.white),
                    tooltip: 'Close selfie check',
                  )),
                  Text(turning ? 'STEP 2 OF 2' : 'STEP 1 OF 2',
                      style: const TextStyle(letterSpacing: 2, color: Color(0xffffcbdf))),
                  const Spacer(),
                  AnimatedOpacity(
                    opacity: !Platform.isAndroid || _preview != null ? 1 : 0,
                    duration: selfieMotionDuration(context),
                    child: AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 250),
                    width: guide, height: (guide * 1.25).clamp(80.0, bounds.maxHeight * .39 + 80).toDouble(),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.all(Radius.elliptical(guide / 2, guide * .625)),
                      border: Border.all(width: 2.5, color: _hint.startsWith('Hold')
                        ? const Color(0xffaff0ce) : const Color(0xffffcbdf)),
                    ),
                  )),
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      if (turning && !_busy && (!Platform.isAndroid || _preview != null))
                        _TurnArrow(left: left),
                      const SizedBox(height: 6),
                      Text(Platform.isAndroid && _preview == null ? 'Opening live camera…' : label, textAlign: TextAlign.center, style: theme.textTheme.headlineSmall?.copyWith(color: Colors.white)),
                      const SizedBox(height: 4),
                      Semantics(liveRegion: true, child: Text(
                        Platform.isAndroid && _preview == null ? 'The guide appears when the preview is ready.' : _hint, textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xfff4dce8)))),
                      if (_busy) const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: LinearProgressIndicator(color: Color(0xffffcbdf)),
                      ),
                      TextButton(onPressed: () => _reset(null), child: const Text('Restart', style: TextStyle(color: Colors.white))),
                    ]),
                  ),
                ],
              );
            }),
          ),
        ],
      ),
    );
  }
}

({Uint8List pixels, int width, int height}) buildSelfiePreview(
  CameraImage frame, int rotation,
) {
  if (frame.format.group != ImageFormatGroup.yuv420 || frame.planes.length != 3) {
    throw const FormatException('Expected three camera preview planes');
  }
  final width = frame.width, height = frame.height;
  final stride = (((width > height ? width : height) + 223) ~/ 224)
      .clamp(1, 16).toInt();
  final w = width ~/ stride, h = height ~/ stride;
  final angle = rotation % 360;
  final rotated = angle == 90 || angle == 270;
  final ow = rotated ? h : w, oh = rotated ? w : h;
  final rgba = Uint8List(ow * oh * 4);
  final y = frame.planes[0], u = frame.planes[1], v = frame.planes[2];
  int sample(Plane plane, int x, int row) =>
      plane.bytes[row * plane.bytesPerRow + x * (plane.bytesPerPixel ?? 1)];
  int channel(int value) => (value >> 8).clamp(0, 255).toInt();
  try {
    for (var dy = 0; dy < oh; dy++) {
      for (var dx = 0; dx < ow; dx++) {
        final mx = ow - 1 - dx;
        final (sx, sy) = switch (angle) {
          90 => (dy, h - 1 - mx),
          180 => (w - 1 - mx, h - 1 - dy),
          270 => (w - 1 - dy, mx),
          _ => (mx, dy),
        };
        final x = sx * stride, row = sy * stride;
        final luma = 298 * (sample(y, x, row) - 16);
        final cb = sample(u, x ~/ 2, row ~/ 2) - 128;
        final cr = sample(v, x ~/ 2, row ~/ 2) - 128;
        final at = (dy * ow + dx) * 4;
        rgba[at] = channel(luma + 409 * cr + 128);
        rgba[at + 1] = channel(luma - 100 * cb - 208 * cr + 128);
        rgba[at + 2] = channel(luma + 516 * cb + 128);
        rgba[at + 3] = 255;
      }
    }
    return (pixels: rgba, width: ow, height: oh);
  } catch (_) {
    rgba.fillRange(0, rgba.length, 0);
    rethrow;
  }
}

Duration selfieMotionDuration(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 340);

class SelfieStageSurface extends StatelessWidget {
  const SelfieStageSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: RadialGradient(
        center: Alignment(-.65, -.7),
        radius: 1.4,
        colors: [Color(0xff532f57), Color(0xff2f1d3a), Color(0xff190f23)],
      ),
    ),
    child: SizedBox.expand(child: child),
  );
}

// Native vector artwork stays crisp without loading a bitmap or exposing a photo.
class SelfieStageArt extends StatelessWidget {
  const SelfieStageArt({super.key, required this.icon, this.working = false});
  final IconData icon;
  final bool working;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: .9, end: 1),
          curve: Curves.easeOutCubic,
          duration: selfieMotionDuration(context),
          builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
          child: SizedBox.square(
            dimension: 132,
            child: Stack(alignment: Alignment.center, children: [
              Container(
                width: 112,
                height: 112,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft, end: Alignment.bottomRight,
                    colors: [Color(0xfff7bad8), Color(0xffa96da8), Color(0xff734987)],
                  ),
                  boxShadow: [BoxShadow(color: Color(0x66994d95), blurRadius: 26)],
                ),
                child: Icon(icon, size: 48, color: const Color(0xff321733)),
              ),
              if (working && !reduceMotion)
                const SizedBox.square(
                  dimension: 132,
                  child: CircularProgressIndicator(
                    color: Color(0xffffd4e9),
                    backgroundColor: Color(0x40ffd4e9),
                    strokeWidth: 2,
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _TurnArrow extends StatelessWidget {
  const _TurnArrow({required this.left});
  final bool left;

  @override
  Widget build(BuildContext context) {
    final motion = !MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        key: ValueKey(left),
        tween: Tween(begin: 0.0, end: left ? -24.0 : 24.0),
        duration: motion ? const Duration(milliseconds: 700) : Duration.zero,
        curve: Curves.easeOutCubic,
        builder: (_, dx, child) => Transform.translate(offset: Offset(dx, 0), child: child),
        child: Icon(left ? Icons.west_rounded : Icons.east_rounded, size: 42, color: const Color(0xffffcbdf)),
      ),
    );
  }
}

Uint8List makeSelfieJpeg(Uint8List bytes) {
  final decoded = img.decodeJpg(bytes);
  if (decoded == null) throw const FormatException('Not a camera JPEG');
  return _safeJpeg(decoded);
}

Uint8List makePilotPhotoJpeg(Uint8List bytes) {
  final decoded = img.decodePng(bytes);
  if (decoded == null) {
    throw const FormatException('Unreadable normalized gallery pixels');
  }
  return _safeJpeg(decoded);
}

Uint8List _safeJpeg(img.Image decoded) {
  final upright = img.bakeOrientation(decoded);
  final larger = upright.width > upright.height
      ? upright.width
      : upright.height;
  final image = larger <= 640
      ? upright
      : img.copyResize(
          upright,
          width: upright.width >= upright.height ? 640 : null,
          height: upright.height > upright.width ? 640 : null,
          interpolation: img.Interpolation.average,
        );
  // Use a fresh image so camera EXIF, including any location, never leaves the device.
  final clean = img.Image(
    width: image.width,
    height: image.height,
    numChannels: 3,
  );
  img.compositeImage(clean, image);
  return img.encodeJpg(clean, quality: 85);
}
