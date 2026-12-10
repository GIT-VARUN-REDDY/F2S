import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/notifications/notifications_sheet.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

class _Routes extends NavigatorObserver {
  int openedSheets = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute<dynamic>) openedSheets++;
  }
}

void main() {
  testWidgets('notification sheet opens once and taps route the exact invite', (
    tester,
  ) async {
    final createdAt = DateTime.now().toIso8601String();
    final items = [
      NotificationDto(
        id: 'retired-hangout-notice',
        type: 'system',
        readAt: createdAt,
        createdAt: createdAt,
        actor: const {'name': 'Prior partner'},
        data: const {
          'event': 'pair_hangout',
          'message': 'Suggested a hangout',
          'pairId': 'pair-1',
        },
      ),
      NotificationDto(
        id: 'later',
        type: 'reaction',
        readAt: null,
        createdAt: createdAt,
        actor: const {'name': 'Kai'},
        data: const {'reaction': 'heart'},
      ),
      NotificationDto(
        id: 'pair-notice',
        type: 'pair_request',
        readAt: null,
        createdAt: createdAt,
        actor: const {
          'name': 'Asha',
          'photo': {
            'thumb': 'https://example.invalid/avatar-thumb.png',
            'url': 'https://example.invalid/avatar-full.png',
          },
        },
        data: const {'requestId': 'request-a', 'message': 'Evening games?'},
      ),
      NotificationDto(
        id: 'game-notice',
        type: 'game_invite',
        readAt: null,
        createdAt: createdAt,
        actor: const {'name': 'Zoya'},
        data: {
          'inviteId': 'invite-b',
          'game': 'chess',
          'pairId': 'pair-1',
          'expiresAt': DateTime.now()
              .add(const Duration(minutes: 2))
              .millisecondsSinceEpoch,
        },
      ),
    ];
    var reads = 0;
    final app = AppState(
      markInboxRead: () async => reads++,
      loadCurrentNotifications: () async =>
          (items: items, unread: items.where((row) => row.isUnread).length),
    )
      ..booted = true
      ..user = UserMe.fromJson({
        'id': 'me',
        'onboarded': true,
        'pairId': 'pair-1',
      })
      ..pair = PairDto.fromJson({
        'id': 'pair-1',
        'partner': {'id': 'z', 'name': 'Zoya'},
      }, 'me');
    addTearDown(app.dispose);
    final observer = _Routes();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildPairzeeTheme(Brightness.light),
        navigatorObservers: [observer],
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () {
                app.handleNotificationRoute('/discover', const {
                  'type': 'pair_request',
                  'requestId': 'request-a',
                  'recipientId': 'me',
                });
                expect(app.takePushNotificationsRequest(), isTrue);
                for (var i = 0; i < 4; i++) {
                  unawaited(showNotificationsSheet(context, app));
                }
              },
              child: const Text('Open notices'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open notices'));
    await tester.pumpAndSettle();
    expect(observer.openedSheets, 1);
    expect(find.text('Asha asked to pair with you'), findsOneWidget);
    expect(find.text('“Evening games?”'), findsOneWidget);
    expect(reads, 1);
    expect(app.unreadNotifs, 0);
    expect(app.notifications.every((row) => !row.isUnread), isTrue);
    expect(find.text('3 unread'), findsNothing);
    expect(find.text('Suggested a hangout'), findsNothing);
    expect(find.text('Prior partner'), findsNothing);
    expect(
      tester
          .widget<AvatarBadge>(find.byWidgetPredicate(
            (widget) => widget is AvatarBadge && widget.name == 'Asha',
          ))
          .photoUrl,
      'https://example.invalid/avatar-thumb.png',
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.getTopLeft(find.text('Asha asked to pair with you')).dy,
      lessThan(tester.getTopLeft(find.text('Kai sent you a heart ❤️')).dy),
    );
    final inviteTitle = find.text('Zoya invited you to Chess');
    await tester.scrollUntilVisible(inviteTitle, 110);
    await tester.tap(inviteTitle);
    await tester.pumpAndSettle();
    expect(find.text('Notifications'), findsNothing);
    expect(observer.openedSheets, 1);
    expect(app.activeTab, 1);
    expect(app.pairSubTab, 0);
    expect(app.focusedGameInviteId, 'invite-b');
  });
  testWidgets('small dark inbox recovers and shows safe fallback for old rows',
      (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var attempts = 0;
    var marks = 0;
    var clears = 0;
    final app = AppState(
        markInboxRead: () async => marks++,
        deleteInbox: () async => clears++,
        loadCurrentNotifications: () async {
          if (attempts++ == 0) throw StateError('unavailable');
          return (
            items: const [
              NotificationDto(
                id: 'legacy',
                type: 'system',
                readAt: null,
                createdAt: 'invalid date',
                actor: {
                  'name': 31,
                  'photo': {'thumb': false}
                },
                data: {
                  'message': ['legacy', 'list']
                },
              ),
            ],
            unread: 1,
          );
        })
      ..user = UserMe.fromJson({'id': 'me'});
    addTearDown(app.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: buildPairzeeTheme(Brightness.dark),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => unawaited(showNotificationsSheet(context, app)),
            child: const Text('Open notices'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open notices'));
    await tester.pumpAndSettle();
    expect(find.text('Could not load notifications.'), findsOneWidget);
    expect(marks, 0);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Pairzee update'), findsOneWidget);
    expect(marks, 1);
    expect(app.unreadNotifs, 0);
    await tester.tap(find.byTooltip('Inbox actions'));
    await tester.pumpAndSettle();
    expect(find.text('Mark all as read'), findsNothing);
    expect(find.text('Clear past notifications'), findsNothing);
    await tester.tap(find.text('Clear notifications'));
    await tester.pumpAndSettle();
    expect(clears, 1);
    expect(app.notifications, isEmpty);
    expect(app.unreadNotifs, 0);
    expect(find.text('You are all caught up.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
