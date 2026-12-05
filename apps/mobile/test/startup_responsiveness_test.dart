import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/growth.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/core/read_retry.dart';
import 'package:pairzee/features/discover/discover_screen.dart';
import 'package:pairzee/features/notifications/notifications_sheet.dart';
import 'package:pairzee/main.dart';
import 'package:pairzee/theme/pairzee_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _user = UserMe.fromJson({'id': 'test-user', 'onboarded': true});
typedef _Notifs = ({List<NotificationDto> items, int unread});
const _noNotifications = (items: <NotificationDto>[], unread: 0);

class _StartingApp extends AppState {
  _StartingApp({
    required super.loadCurrentUser,
    required super.loadCurrentPair,
    required super.loadCurrentNotifications,
  });

  var socketStarts = 0;

  @override
  Future<void> connectSocket() async {
    socketStarts++;
  }
}

DioException _gatewayError(int status) {
  final options = RequestOptions(path: '/auth/me');
  return DioException.badResponse(
    statusCode: status,
    requestOptions: options,
    response: Response(requestOptions: options, statusCode: status),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({
        'pairzee.discover_tutorial.test-user': true,
      }));

  test(
      'starts socket without waiting for pair/notifications and coalesces refresh',
      () async {
    final pair = Completer<PairDto?>();
    final notifications = Completer<_Notifs>();
    var pairReads = 0;
    var notificationReads = 0;
    final app = _StartingApp(
      loadCurrentUser: () async => _user,
      loadCurrentPair: (_) {
        pairReads++;
        return pair.future;
      },
      loadCurrentNotifications: () {
        notificationReads++;
        return notifications.future;
      },
    );
    final startup = app.refreshSession();
    await Future<void>.delayed(Duration.zero);
    expect(app.user?.id, _user.id);
    expect(app.socketStarts, 1);
    expect(app.pairRefreshing, true);
    final duplicate = app.refreshPairSpace();
    final inbox = app.loadNotifications();
    expect(pairReads, 1);
    expect(notificationReads, 1);
    pair.complete(null);
    notifications.complete(_noNotifications);
    await Future.wait([startup, duplicate, inbox]);
    app.disconnectSocket();
  });

  test('an in-flight account snapshot cannot undo a later disconnect',
      () async {
    final stale = Completer<UserMe?>();
    final app = AppState(loadCurrentUser: () => stale.future);
    final pending = app.refreshSession();
    app.disconnectSocket();
    stale.complete(_user);
    await pending;
    expect(app.user, isNull);
    expect(app.recoveringSession, false);
  });

  testWidgets('ordinary app state changes leave MaterialApp intact',
      (tester) async {
    final app = AppState();
    await tester.pumpWidget(PairzeeApp(appState: app, checkForUpdates: false));
    final shell = find.byType(MaterialApp);
    final first = tester.widget<MaterialApp>(shell);
    app.setTab(2);
    await tester.pump();
    expect(tester.widget<MaterialApp>(shell), same(first));
    await app.setThemeMode(ThemeMode.dark);
    await tester.pump();
    expect(tester.widget<MaterialApp>(shell).themeMode, ThemeMode.dark);
  });

  testWidgets('inbox opens before network and ends empty only after success',
      (tester) async {
    final response = Completer<_Notifs>();
    final app = AppState(loadCurrentNotifications: () => response.future)
      ..user = _user;
    await tester.pumpWidget(MaterialApp(
      theme: buildPairzeeTheme(Brightness.light),
      home: Scaffold(body: Builder(builder: (context) {
        return TextButton(
          onPressed: () => showNotificationsSheet(context, app),
          child: const Text('Show inbox'),
        );
      })),
    ));
    await tester.tap(find.text('Show inbox'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Loading notifications'), findsOneWidget);
    expect(find.text('You are all caught up.'), findsNothing);
    response.complete(_noNotifications);
    await tester.pumpAndSettle();
    expect(find.text('You are all caught up.'), findsOneWidget);
  });

  testWidgets('Discover displays a ready deck while requests are pending',
      (tester) async {
    final pending = Completer<List<Map<String, dynamic>>>();
    final app = AppState()..user = _user;
    await tester.pumpWidget(MaterialApp(
      theme: buildPairzeeTheme(Brightness.light),
      home: Scaffold(
          body: DiscoverScreen(
        appState: app,
        loadRequests: () => pending.future,
        loadGrowth: () async => const GrowthStatus(enabled: false),
        loadPage: ({
          int minAge = 18,
          int maxAge = 80,
          int? maxKm,
          bool verifiedOnly = false,
          bool onlineOnly = false,
          List<String> genders = const [],
          List<String> interests = const [],
          String? cursor,
        }) async =>
            (
          items: const [ProfileDto(id: 'synthetic', name: 'Preview Person')],
          nextCursor: null,
        ),
      )),
    ));
    await tester.pump();
    expect(find.text('Preview Person'), findsOneWidget);
    expect(pending.isCompleted, false);
    pending.complete(const []);
    await tester.pump();
    expect(find.text('Preview Person'), findsOneWidget);
  });

  test('a fast gateway failure retries one allowlisted read only', () async {
    var reads = 0;
    final result = await retryEarlyGatewayRead(
      '/auth/me',
      () async {
        if (++reads == 1) throw _gatewayError(503);
        return 'ok';
      },
      stillCurrent: () => true,
      pause: (_) async {},
    );
    expect(result, 'ok');
    expect(reads, 2);
    for (final (path, status) in [
      ('/auth/refresh', 503),
      ('/auth/me', 401),
      ('/notifications', 429)
    ]) {
      var attempts = 0;
      await expectLater(
          retryEarlyGatewayRead(
            path,
            () async {
              attempts++;
              throw _gatewayError(status);
            },
            stillCurrent: () => true,
            pause: (_) async {},
          ),
          throwsA(isA<DioException>()));
      expect(attempts, 1);
    }
  });

  test('a changed session cancels the scheduled retry', () async {
    var active = true;
    var attempts = 0;
    await expectLater(
        retryEarlyGatewayRead(
          '/pairs/current',
          () async {
            attempts++;
            throw _gatewayError(502);
          },
          stillCurrent: () => active,
          pause: (_) async => active = false,
        ),
        throwsA(isA<DioException>()));
    expect(attempts, 1);
  });
}
