import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/calls/call_recovery.dart';

void main() {
  testWidgets('retries without overlapping when the socket returns', (tester) async {
    final recovery = CallRecovery();
    var connected = false;
    var attempts = 0;
    var sends = 0;
    recovery.start(attempt: (current) async {
      attempts++;
      if (connected && current()) sends++;
    }, expired: () => fail('recovery was cancelled before expiry'));
    await tester.pump(const Duration(seconds: 2));
    expect((attempts, sends), (1, 0));
    connected = true;
    await tester.pump(const Duration(seconds: 3));
    expect((attempts, sends), (2, 1));
    recovery.stop();
    await tester.pump(const Duration(seconds: 50));
    expect((attempts, sends), (2, 1));
  });

  testWidgets('a late retry cannot act after hangup or enter the next call', (tester) async {
    final recovery = CallRecovery();
    final stalled = Completer<void>();
    var staleSends = 0;
    var freshSends = 0;
    recovery.start(attempt: (current) async {
      await stalled.future;
      if (current()) staleSends++;
    }, expired: () => fail('cancelled outage expired'));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 6));
    recovery.stop();
    recovery.start(attempt: (current) async {
      if (current()) freshSends++;
    }, expired: () => fail('fresh outage expired'));
    stalled.complete();
    await tester.pump(const Duration(seconds: 2));
    expect((staleSends, freshSends), (0, 1));
    recovery.stop();
  });

  testWidgets('timeout stays bounded while an attempt is stuck', (tester) async {
    final recovery = CallRecovery();
    final stalled = Completer<void>();
    var attempts = 0;
    var expired = 0;
    recovery.start(attempt: (current) async {
      attempts++;
      await stalled.future;
      expect(current(), isFalse);
    }, expired: () => expired++);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 38));
    expect((attempts, expired, recovery.active), (1, 1, false));
    stalled.complete();
    await tester.pump(const Duration(seconds: 50));
    expect((attempts, expired), (1, 1));
  });
}
