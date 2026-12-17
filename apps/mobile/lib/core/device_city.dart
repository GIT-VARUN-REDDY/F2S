import 'dart:async';

import 'package:flutter/services.dart';

/// Resolves a city/town after a user explicitly asks to use their location.
/// A failed lookup never replaces a city the user has entered.
class DeviceCity {
  static const _channel = MethodChannel('app.pairzee/city');

  static String? cityLabel(String? raw) {
    final label = raw?.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (label == null || label.isEmpty || label.length > 80 ||
        label.contains(',') || label.contains('/') ||
        RegExp(r'^[0-9 .+\-]+$').hasMatch(label)) {
      return null;
    }
    return label;
  }

  static Future<String?> lookup(double lat, double lng) async {
    if (!lat.isFinite || !lng.isFinite ||
        lat < -90 || lat > 90 || lng < -180 || lng > 180) {
      return null;
    }
    try {
      return cityLabel(await _channel.invokeMethod<String>('lookup', {
        'lat': lat,
        'lng': lng,
      }).timeout(const Duration(seconds: 5)));
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    } on TimeoutException {
      return null;
    }
  }
}
