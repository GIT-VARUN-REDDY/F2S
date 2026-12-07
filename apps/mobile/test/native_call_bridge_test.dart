import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/native_call_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a stale native scope response cannot re-enroll an unpaired device',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      const channel = MethodChannel('app.pairzee/native_calls');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final delayedOldPair = Completer<bool>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'scope');
        return call.arguments['pairId'] == null
            ? false
            : await delayedOldPair.future;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        debugDefaultTargetPlatformOverride = null;
        NativeCallBridge.enrolled = false;
      });

      final previous = NativeCallBridge.syncScope('me', 'old');
      await NativeCallBridge.syncScope('me', null);
      expect(NativeCallBridge.enrolled, isFalse);
      delayedOldPair.complete(true);
      await previous;
      expect(NativeCallBridge.enrolled, isFalse);
    },
    skip: !const bool.fromEnvironment('PAIRZEE_NATIVE_CALL_UI'),
  );
  const id = 'ee26b10e-6d74-4bc2-9a0e-5d2423258829';
  final fields = <String, dynamic>{
    'callId': id,
    'verb': 'answer',
    'expiresAt': 45000,
    'accountId': 'account',
    'pairId': 'pair',
  };
  final before = DateTime.fromMillisecondsSinceEpoch(1000);
  test('answer applies only to the exact pending account, pair and call', () {
    final action = AndroidCallAction.parse(fields)!;
    expect(action.answer, isTrue);
    expect(
      action.appliesTo(id: id, account: 'account', pair: 'pair', now: before),
      isTrue,
    );
    expect(
      action.appliesTo(
        id: 'different',
        account: 'account',
        pair: 'pair',
        now: before,
      ),
      isFalse,
    );
    expect(
      action.appliesTo(id: id, account: 'other', pair: 'pair', now: before),
      isFalse,
    );
    expect(
      action.appliesTo(id: id, account: 'account', pair: 'other', now: before),
      isFalse,
    );
    expect(
      action.appliesTo(
        id: id,
        account: 'account',
        pair: 'pair',
        now: action.expiresAt,
      ),
      isFalse,
    );
  });
  test(
    'unknown verbs, malformed identifier, and invalid timestamps cannot act',
    () {
      expect(AndroidCallAction.parse({...fields, 'verb': 'connect'}), isNull);
      expect(
        AndroidCallAction.parse({...fields, 'verb': 'decline'})!.answer,
        isFalse,
      );
      expect(
        AndroidCallAction.parse({...fields, 'callId': 'not a call'}),
        isNull,
      );
      expect(AndroidCallAction.parse({...fields, 'expiresAt': -1}), isNull);
      expect(
        AndroidCallAction.parse({...fields, 'expiresAt': '45000'}),
        isNull,
      );
    },
  );
}
