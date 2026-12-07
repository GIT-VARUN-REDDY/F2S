import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/calls/outgoing_ringback.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('app.pairzee/native_calls');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('starts and stops Android ringback once per outgoing invite', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final changes = <bool>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'ringback');
      changes.add(call.arguments as bool);
      return null;
    });
    final ringback = OutgoingRingback();
    ringback.stop();
    ringback.start();
    ringback.start();
    ringback.stop();
    ringback.stop();
    ringback.start();
    ringback.stop();
    expect(changes, [true, false, true, false]);
  });

  test('stop is sent while the platform start response is still pending',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final startAck = Completer<void>();
    final changes = <bool>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      final playing = call.arguments as bool;
      changes.add(playing);
      if (playing) await startAck.future;
      return null;
    });
    final ringback = OutgoingRingback();
    ringback.start();
    ringback.stop();
    expect(changes, [true, false]);
    startAck.complete();
    await Future<void>.delayed(Duration.zero);
    expect(changes, [true, false]);
  });

  test('does not call Android channel on other platforms', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final changes = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      changes.add(call);
      return null;
    });
    final ringback = OutgoingRingback();
    ringback.start();
    ringback.stop();
    expect(changes, isEmpty);
  });
}
