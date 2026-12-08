import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/calls/reconnecting_tone.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('app.pairzee/native_calls');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('cue is idempotent and stops without waiting for an Android reply',
      () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final startAck = Completer<void>();
    final changes = <bool>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'reconnectingTone');
      final play = call.arguments as bool;
      changes.add(play);
      if (play) await startAck.future;
      return null;
    });
    final tone = ReconnectingTone();
    tone.stop();
    tone.start();
    tone.start();
    tone.stop();
    tone.stop();
    expect(changes, [true, false]);
    startAck.complete();
    await Future<void>.delayed(Duration.zero);
    expect(changes, [true, false]);
  });

  test('cue does not depend on the Android channel on other platforms', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    ReconnectingTone()
      ..start()
      ..stop();
    expect(calls, isEmpty);
  });
}
