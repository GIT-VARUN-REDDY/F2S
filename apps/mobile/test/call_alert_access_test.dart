import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:pairzee/features/calls/call_alert_access.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Widget mount({
    required Future<bool?> Function() notifications,
    Future<bool?> Function()? requestNotifications,
    required Future<bool?> Function() fullScreen,
    required Future<bool> Function() openSettings,
    bool settingsEntry = false,
  }) => MaterialApp(
    home: Scaffold(
      body: CallAlertAccess(
        readNotifications: notifications,
        requestNotifications: requestNotifications ?? () async => null,
        readAccess: fullScreen,
        openSettings: openSettings,
        settingsEntry: settingsEntry,
      ),
    ),
  );

  testWidgets('offers native permission before optional full-screen Settings', (
    tester,
  ) async {
    var notifications = false;
    var fullScreen = false;
    var requests = 0;
    var settingsOpens = 0;
    await tester.pumpWidget(
      mount(
        notifications: () async => notifications,
        requestNotifications: () async {
          requests++;
          return notifications = true;
        },
        fullScreen: () async => fullScreen,
        openSettings: () async {
          settingsOpens++;
          return true;
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Turn on notifications'), findsOneWidget);
    expect(find.text('Allow in Settings'), findsNothing);
    expect(requests, 0);
    await tester.tap(find.text('Allow notifications'));
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(settingsOpens, 0);
    expect(find.text('Show calls on the lock screen'), findsOneWidget);

    await tester.tap(find.text('Allow in Settings'));
    await tester.pumpAndSettle();
    expect(settingsOpens, 1);
    fullScreen = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Show calls on the lock screen'), findsNothing);
  });

  testWidgets('denial is not reported as a grant or redirected to Settings', (
    tester,
  ) async {
    var settingsOpens = 0;
    await tester.pumpWidget(
      mount(
        notifications: () async => false,
        requestNotifications: () async => false,
        fullScreen: () async => true,
        openSettings: () async {
          settingsOpens++;
          return true;
        },
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Allow notifications'));
    await tester.pumpAndSettle();
    expect(find.text('Turn on notifications'), findsOneWidget);
    expect(find.textContaining('Notifications are still off'), findsOneWidget);
    expect(settingsOpens, 0);
  });

  testWidgets('defer persists without removing the Notifications entry', (
    tester,
  ) async {
    Widget page({bool entry = false}) => mount(
      notifications: () async => true,
      fullScreen: () async => false,
      openSettings: () async => false,
      settingsEntry: entry,
    );
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(page());
    await tester.pumpAndSettle();
    expect(find.text('Allow in Settings'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(page(entry: true));
    await tester.pumpAndSettle();
    expect(find.text('Notifications enabled'), findsOneWidget);
    await tester.tap(find.text('Full-screen call alerts'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('search for Full-screen notifications'),
      findsOneWidget,
    );
  });

  testWidgets(
    'regular notifications still work without special access support',
    (tester) async {
      var notifications = false;
      await tester.pumpWidget(
        mount(
          notifications: () async => notifications,
          requestNotifications: () async => notifications = true,
          fullScreen: () async => null,
          openSettings: () async => throw StateError('must not open'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Turn on notifications'), findsOneWidget);
      await tester.tap(find.text('Allow notifications'));
      await tester.pumpAndSettle();
      expect(find.text('Turn on notifications'), findsNothing);
      expect(find.text('Show calls on the lock screen'), findsNothing);
    },
  );

  testWidgets('no prompt appears on an unsupported device', (tester) async {
    await tester.pumpWidget(
      mount(
        notifications: () async => null,
        fullScreen: () async => null,
        openSettings: () async => throw StateError('must not open'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Turn on notifications'), findsNothing);
    expect(find.text('Show calls on the lock screen'), findsNothing);
  });

  testWidgets(
    'notification consent calls the Android runtime dialog channel',
    (tester) async {
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      const channel = MethodChannel(
        'dexterous.com/flutter/local_notifications',
      );
      final calls = <String>[];
      var granted = false;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'requestNotificationsPermission') granted = true;
        return granted;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: TargetPlatform.android),
          home: Scaffold(
            body: CallAlertAccess(
              readAccess: () async => false,
              openSettings: () async => throw StateError('must not open'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, ['areNotificationsEnabled']);
      await tester.tap(find.text('Allow notifications'));
      await tester.pumpAndSettle();
      expect(calls, [
        'areNotificationsEnabled',
        'areNotificationsEnabled',
        'requestNotificationsPermission',
        'areNotificationsEnabled',
      ]);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );
}
