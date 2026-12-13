import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

import '../../core/api_client.dart';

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
  bool _left = false;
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
      );
      await pending.initialize();
      await pending.lockCaptureOrientation(DeviceOrientation.portraitUp);
      if (epoch != _epoch || !mounted) return;
      _camera = pending;
      pending = null;
      setState(() {
        _step = _Step.front;
        _busy = false;
      });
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

  Future<void> _capture() async {
    final camera = _camera;
    if (camera == null || _busy) return;
    final epoch = _epoch;
    setState(() {
      _busy = true;
      _error = null;
    });
    final submission = _submission = CancelTokenSource();
    Uint8List? frame;
    Uint8List? raw;
    XFile? file;
    try {
      file = await camera.takePicture();
      raw = await file.readAsBytes();
      final original = raw;
      final captured = await compute(makeSelfieJpeg, original);
      frame = captured;
      if (!mounted || epoch != _epoch) return;
      if (_step == _Step.front) {
        final challenge = await (widget.onStart ?? ApiClient.startLiveSelfie)(
          sha256.convert(captured).toString(),
          submission,
        );
        if (!mounted || epoch != _epoch) return;
        _front = captured;
        frame = null;
        _challenge = challenge.id;
        setState(() {
          _left = challenge.direction == 1;
          _step = _Step.turning;
        });
      } else {
        final verified = await (widget.onSubmit ?? ApiClient.submitLiveSelfie)(
          _challenge!,
          _front!,
          captured,
          submission,
        );
        if (mounted && epoch == _epoch) Navigator.of(context).pop(verified);
      }
    } on ApiError catch (e) {
      if (mounted && epoch == _epoch) _reset(e.message);
    } catch (_) {
      if (mounted && epoch == _epoch) {
        _reset('Couldn’t use that capture. Try again in good light.');
      }
    } finally {
      raw?.fillRange(0, raw.length, 0);
      frame?.fillRange(0, frame.length, 0);
      if (file != null) {
        try {
          await File(file.path).delete();
        } on FileSystemException {
          /* OS cache is app-private. */
        }
      }
      if (identical(_submission, submission)) _submission = null;
      if (mounted && epoch == _epoch) setState(() => _busy = false);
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
                _left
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
                  : 'Keep your whole face visible and take the shot when ready.',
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
            FilledButton(
              onPressed: _busy
                  ? null
                  : _step == _Step.consent
                  ? _start
                  : _capture,
              child: Text(
                _busy
                    ? 'Please wait…'
                    : _step == _Step.consent
                    ? 'Agree and open camera'
                    : _step == _Step.front
                    ? 'Take first shot'
                    : 'Take second shot',
              ),
            ),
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
  if (decoded == null) throw const FormatException('Unreadable normalized gallery pixels');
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
