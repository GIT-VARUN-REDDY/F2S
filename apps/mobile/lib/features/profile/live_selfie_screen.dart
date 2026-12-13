import 'dart:async';

import 'package:camera/camera.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

import '../../core/api_client.dart';
import 'live_pose_hold.dart';

/// The verification captures never use the profile uploader or photo gallery.
class LiveSelfieScreen extends StatefulWidget {
  const LiveSelfieScreen({super.key, this.onStart, this.onSubmit})
    : assert((onStart == null) == (onSubmit == null));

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

  @override
  State<LiveSelfieScreen> createState() => _LiveSelfieScreenState();
}

enum _Step { consent, front, turning }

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
  Timer? _deadline;
  String _hint = 'Center your face in the frame.';
  Uint8List? _front;
  String? _error;
  CancelTokenSource? _submission;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.inactive ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached) &&
        _step != _Step.consent) {
      _reset('The camera session ended. Start again when ready.');
    }
  }

  void _wipe() {
    final front = _front;
    front?.fillRange(0, front.length, 0);
    _front = null;
  }

  void _reset(String? message) {
    ++_epoch;
    _deadline?.cancel();
    _submission?.cancel();
    final camera = _camera;
    _camera = null;
    if (camera != null) unawaited(camera.dispose());
    _wipe();
    _challenge = null;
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
    ++_epoch;
    _deadline?.cancel();
    _submission?.cancel();
    final camera = _camera;
    if (camera != null) unawaited(camera.dispose());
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
    try {
      final cameras = await availableCameras();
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
      await pending.initialize();
      await pending.lockCaptureOrientation(DeviceOrientation.portraitUp);
      if (epoch != _epoch || !mounted) return;
      _camera = pending;
      pending = null;
      final camera = _camera!;
      await camera.startImageStream((frame) {
        if (mounted && epoch == _epoch && !_busy && !_analyzing) {
          unawaited(
            _analyze(frame, camera.description.sensorOrientation, epoch),
          );
        }
      });
      if (epoch != _epoch || !mounted) return;
      setState(() {
        _step = _Step.front;
        _busy = false;
      });
      _timeStep(epoch);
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
      await pending?.dispose();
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
            : 'Turn detected. Comparing photos…';
      });
      capture = await _pose.invokeMethod<Uint8List>('jpeg', args);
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
      _analyzing = false;
    }
  }

  Future<void> _verifyFrame(Uint8List captured, double pose, int epoch) async {
    final submission = _submission = CancelTokenSource();
    try {
      if (_step == _Step.front) {
        final challenge = await (widget.onStart ?? ApiClient.startLiveSelfie)(
          sha256.convert(captured).toString(),
          submission,
        );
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
        if (camera?.value.isStreamingImages == true) {
          await camera!.stopImageStream();
        }
        if (!mounted || epoch != _epoch) return;
        final verified = await (widget.onSubmit ?? ApiClient.submitLiveSelfie)(
          _challenge!,
          _front!,
          captured,
          submission,
        );
        if (mounted && epoch == _epoch) Navigator.of(context).pop(verified);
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
    return Scaffold(
      appBar: AppBar(title: const Text('Verify your photo')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
          children: [
            Text(switch (_step) {
              _Step.consent => 'Show that your photo is you',
              _Step.front => 'Look straight at the camera',
              _Step.turning =>
                _direction == 1
                    ? 'Turn slightly to your left'
                    : 'Turn slightly to your right',
            }, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 10),
            Text(
              _step == _Step.consent
                  ? widget.onStart != null
                        ? 'This private test compares the selected photo with two camera shots. The test server checks them in memory without attaching them to any Pairzee account. Use only photos you have permission to test.'
                        : 'Pairzee compares two live camera shots only to your main profile photo. '
                              'The shots stay private and are used only for this check. '
                              'Keep your face in good light. The check doesn’t verify your name or age.'
                  : 'The camera checks your position and captures automatically.',
            ),
            if (_error case final error?) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ],
            const SizedBox(height: 16),
            if (camera != null && camera.value.isInitialized) ...[
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: 310,
                    maxHeight: 370,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: CameraPreview(camera),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (_step == _Step.consent)
              FilledButton(
                onPressed: _busy ? null : _start,
                child: Text(
                  _busy ? 'Opening camera…' : 'Agree and open camera',
                ),
              )
            else ...[
              if (_busy) const LinearProgressIndicator(),
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                child: Text(_hint, textAlign: TextAlign.center),
              ),
              TextButton(
                onPressed: () => _reset(null),
                child: const Text('Restart camera check'),
              ),
            ],
          ],
        ),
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
