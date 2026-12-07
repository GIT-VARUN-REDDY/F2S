import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/calls/call_alert_access.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
      'offers settings at opening and disappears once access is granted',
      (tester) async {
    var allowed = false;
    var opens = 0;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: CallAlertAccess(
      readAccess: () async => allowed,
      openSettings: () async {
        opens++;
        return true;
      },
    ))));
    await tester.pumpAndSettle();
    expect(find.text('Show calls on the lock screen'), findsOneWidget);
    expect(opens, 0);
    await tester.tap(find.text('Open settings'));
    await tester.pumpAndSettle();
    expect(opens, 1);
    allowed = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Show calls on the lock screen'), findsNothing);
  });

  testWidgets(
      'dismissal persists but leaves the Notifications setting available',
      (tester) async {
    Future<bool?> off() async => false;
    Future<bool> open() async => false;
    Widget page({bool entry = false}) => MaterialApp(
            home: Scaffold(
                body: CallAlertAccess(
          readAccess: off,
          openSettings: open,
          settingsEntry: entry,
        )));
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(find.text('Open settings'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(page(entry: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Full-screen call alerts'));
    await tester.pumpAndSettle();
    expect(
        find.text(
            'Open Android Settings and search for Full-screen notifications.'),
        findsOneWidget);
  });

  testWidgets('no prompt appears on an unsupported device', (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: CallAlertAccess(
      readAccess: () async => null,
      openSettings: () async => throw StateError('must not open'),
    ))));
    await tester.pumpAndSettle();
    expect(find.text('Show calls on the lock screen'), findsNothing);
  });
}
