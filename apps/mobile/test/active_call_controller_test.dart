import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/calls/active_call_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('app.pairzee/active_call_test');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const codec = StandardMethodCodec();

  Future<void> event(String method, int id, {bool? active, bool? held}) async {
    final complete = Completer<void>();
    await messenger.handlePlatformMessage(
      channel.name,
      codec.encodeMethodCall(MethodCall(method, {'id': id, 'active': active, 'held': held})),
      (_) => complete.complete(),
    );
    await complete.future;
  }

  test('rejects stale End call and releases only the current lease', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    final controller = ActiveCallController(channel: channel, available: true);
    addTearDown(controller.dispose);
    var ended = 0;
    expect(await controller.start(video: false, onEnd: () => ended++), isTrue);
    final old = calls.single.arguments['id'] as int;
    expect(await controller.start(video: true, onEnd: () => ended++), isTrue);
    final current = calls.last.arguments['id'] as int;
    expect(calls[1].method, 'stop');
    expect(calls[1].arguments['id'], old);
    expect(calls.last.arguments['video'], isTrue);
    await event('hangUp', old);
    expect(ended, 0);
    await event('hangUp', current);
    await event('serviceLost', current);
    expect(ended, 1);
    controller.stop();
    expect(calls.last.method, 'stop');
    expect(calls.last.arguments['id'], current);
  });

  test('PiP callbacks must match the active call ID and clear on hangup', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    final controller = ActiveCallController(channel: channel, available: true);
    addTearDown(controller.dispose);
    expect(await controller.start(video: false, onEnd: () {}), isTrue);
    final old = calls.last.arguments['id'] as int;
    expect(await controller.start(video: true, onEnd: () {}), isTrue);
    final active = calls.last.arguments['id'] as int;
    await event('pictureInPictureChanged', old, active: true);
    expect(controller.pictureInPicture.value, isFalse);
    await event('pictureInPictureChanged', active, active: true);
    expect(controller.pictureInPicture.value, isTrue);
    await event('pictureInPictureChanged', active, active: false);
    expect(controller.pictureInPicture.value, isFalse);
    await event('pictureInPictureChanged', active, active: true);
    controller.stop();
    await event('pictureInPictureChanged', active, active: true);
    expect(controller.pictureInPicture.value, isFalse);
  });

  test('cancel during startup ignores the late service acknowledgment',
      () async {
    final calls = <MethodCall>[];
    final delayed = Completer<bool>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return call.method == 'start' ? delayed.future : true;
    });
    final controller = ActiveCallController(channel: channel, available: true);
    addTearDown(controller.dispose);
    var ended = 0;
    final start = controller.start(video: false, onEnd: () => ended++);
    final id = calls.single.arguments['id'] as int;
    controller.stop();
    delayed.complete(true);
    expect(await start, isFalse);
    expect(calls.last.method, 'stop');
    expect(calls.last.arguments['id'], id);
    await event('hangUp', id);
    expect(ended, 0);
  });

  test('carrier mode entry and exit only update the current lease', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
    final controller = ActiveCallController(channel: channel, available: true);
    addTearDown(controller.dispose);
    var ended = 0;
    await controller.start(video: true, onEnd: () => ended++);
    final id = calls.last.arguments['id'] as int;
    await event('systemHoldChanged', id - 1, held: true);
    expect(controller.systemHold.value, isFalse);
    await event('systemHoldChanged', id, held: true);
    expect(controller.systemHold.value, isTrue);
    await controller.requestBackground();
    expect(calls.last.method, 'background');
    expect(calls.last.arguments['id'], id);
    expect(ended, 0);
    await event('systemHoldChanged', id, held: false);
    expect(controller.systemHold.value, isFalse);
    await event('systemHoldChanged', id, held: true);
    controller.stop();
    expect(controller.systemHold.value, isFalse);
    await event('systemHoldChanged', id, held: true);
    expect(controller.systemHold.value, isFalse);
  });

  test('an unavailable service leaves the in-app call free to continue',
      () async {
    messenger.setMockMethodCallHandler(channel, (_) async => false);
    final controller = ActiveCallController(channel: channel, available: true);
    addTearDown(controller.dispose);
    expect(await controller.start(video: false, onEnd: () => fail('ended')),
        isFalse);
  });
}
