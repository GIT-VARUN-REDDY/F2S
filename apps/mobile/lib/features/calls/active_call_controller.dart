import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Requests an Android microphone/camera foreground lease for an accepted
/// Pairzee call. The lease is process-local; it never restores a finished call.
class ActiveCallController {
  ActiveCallController({
    MethodChannel channel = const MethodChannel('app.pairzee/active_call'),
    bool? available,
  })  : _channel = channel,
        _available = available ??
            (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  static int _nextId = 0;
  final MethodChannel _channel;
  final bool _available;
  int? _lease;
  bool _disposed = false;
  bool _listening = false;
  VoidCallback? _onEnd;
  final _pictureInPicture = ValueNotifier(false);
  final _systemHold = ValueNotifier(false);
  ValueListenable<bool> get systemHold => _systemHold;
  ValueListenable<bool> get pictureInPicture => _pictureInPicture;

  Future<bool> start({required bool video, required VoidCallback onEnd}) async {
    if (!_available) return false;
    stop();
    _pictureInPicture.value = false;
    if (!_listening) {
      _channel.setMethodCallHandler(_onNativeEvent);
      _listening = true;
    }
    final id = ++_nextId;
    _lease = id;
    _onEnd = onEnd;
    bool started;
    try {
      started = await _channel.invokeMethod<bool>('start', {
            'id': id,
            'video': video,
          }) ??
          false;
    } on PlatformException {
      started = false;
    } on MissingPluginException {
      started = false;
    }
    if (_lease != id) return false;
    if (!started) {
      _lease = null;
      _onEnd = null;
      _pictureInPicture.value = false;
    }
    return started;
  }

  bool get canRequestBackground => _available && _lease != null;

  Future<void> requestBackground() async {
    final id = _lease;
    if (id == null) return;
    try {
      await _channel.invokeMethod<bool>('background', {'id': id});
    } on MissingPluginException {
      // Not supported on this host.
    } on PlatformException {
      // Keep the foreground call active when Android declines.
    }
  }

  Future<void> _onNativeEvent(MethodCall call) async {
    final args = call.arguments;
    if (call.method == 'systemHoldChanged') {
      if (args is Map && _lease != null && args['id'] == _lease) {
        _systemHold.value = args['held'] == true;
      }
      return;
    }
    if (call.method == 'pictureInPictureChanged') {
      if (args is Map && _lease != null && args['id'] == _lease) {
        _pictureInPicture.value = args['active'] == true;
      }
      return;
    }
    if ((call.method == 'hangUp' || call.method == 'serviceLost') &&
        args is Map &&
        _lease != null &&
        args['id'] == _lease) {
      final onEnd = _onEnd;
      _onEnd = null;
      onEnd?.call();
    }
  }

  void stop() {
    final id = _lease;
    _lease = null;
    _onEnd = null;
    if (_systemHold.value) _systemHold.value = false;
    if (id != null) {
      unawaited(_stopNative(id).whenComplete(() {
        if (!_disposed && _lease == null) _pictureInPicture.value = false;
      }));
    }
  }

  Future<void> _stopNative(int id) async {
    try {
      await _channel.invokeMethod<bool>('stop', {'id': id});
    } on MissingPluginException {
      // Platform cannot host a background call.
    } on PlatformException {
      // An Android lifecycle shutdown may already have removed the service.
    }
  }

  void dispose() {
    _disposed = true;
    stop();
    if (_listening) {
      _channel.setMethodCallHandler(null);
      _listening = false;
    }
    _pictureInPicture.dispose();
    _systemHold.dispose();
  }
}
