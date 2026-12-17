import 'package:flutter/services.dart';

/// Android's Share → Pairzee handoff. Does not start a shared session.
class YouTubeShareIntake {
  YouTubeShareIntake._();
  static final instance = YouTubeShareIntake._();
  static const _channel = MethodChannel('app.pairzee/youtube_share');

  /// Pump on launch and on resume as well as when Android sends `available`.
  /// Keep the return value until the signed-in Pair Space is ready to present it.
  Future<String?> takePending() async {
    try {
      return await _channel.invokeMethod<String>('takePending');
    } on MissingPluginException {
      return null;
    }
  }

  void setOnAvailable(Future<void> Function()? handler) {
    if (handler == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'available') await handler();
    });
  }
}
