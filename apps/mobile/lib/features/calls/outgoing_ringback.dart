import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Local audio feedback while the server-confirmed outgoing invite is ringing.
/// It is independent of Android's incoming notification permissions.
class OutgoingRingback {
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
    // Requests on one channel are delivered FIFO. Do not wait for an old
    // start reply before sending stop: it may arrive after the call ended.
    unawaited(_notifyAndroid(playing));
  }

  Future<void> _notifyAndroid(bool playing) async {
    try {
      await _channel.invokeMethod<void>('ringback', playing);
    } catch (_) {
      // Audio feedback is optional; it must not change call signaling.
    }
  }
}
