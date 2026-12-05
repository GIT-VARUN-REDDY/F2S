import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/native_call_bridge.dart';

void main() {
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
        isTrue);
    expect(
        action.appliesTo(
            id: 'different', account: 'account', pair: 'pair', now: before),
        isFalse);
    expect(
        action.appliesTo(id: id, account: 'other', pair: 'pair', now: before),
        isFalse);
    expect(
        action.appliesTo(
            id: id, account: 'account', pair: 'other', now: before),
        isFalse);
    expect(
        action.appliesTo(
            id: id, account: 'account', pair: 'pair', now: action.expiresAt),
        isFalse);
  });
  test('unknown verbs, malformed identifier, and invalid timestamps cannot act',
      () {
    expect(AndroidCallAction.parse({...fields, 'verb': 'connect'}), isNull);
    expect(AndroidCallAction.parse({...fields, 'verb': 'decline'})!.answer,
        isFalse);
    expect(
        AndroidCallAction.parse({...fields, 'callId': 'not a call'}), isNull);
    expect(AndroidCallAction.parse({...fields, 'expiresAt': -1}), isNull);
    expect(AndroidCallAction.parse({...fields, 'expiresAt': '45000'}), isNull);
  });
}
