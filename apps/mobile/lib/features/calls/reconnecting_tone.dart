import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Optional local audio cue, only while an established call is reconnecting.
class ReconnectingTone {
  static const _channel = MethodChannel('app.pairzee/native_calls');
  bool _playing = false;

  void start() => _setPlaying(true);
  void stop() => _setPlaying(false);

  void _setPlaying(bool playing) {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        _playing == playing) {
      return;
    }
    _playing = playing;
    unawaited(_send(playing));
  }

  Future<void> _send(bool playing) async {
    try {
      await _channel.invokeMethod<void>('reconnectingTone', playing);
    } catch (_) {
      // A missing audio route must never interrupt call recovery.
    }
  }
}
