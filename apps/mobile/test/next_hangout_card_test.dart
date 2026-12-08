import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/api_client.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/pair/next_hangout_card.dart';
import 'package:pairzee/features/notifications/notifications_sheet.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

void main() {
  testWidgets('incoming hangout uses the exact revision when accepted',
      (tester) async {
    final app = AppState();
    addTearDown(app.dispose);
    app.user = UserMe.fromJson({
      'id': 'me',
      'name': 'Me',
      'pairId': 'pair-a',
    });
    final start = DateTime.now().add(const Duration(days: 1)).toUtc();
    final plan = {
      'id': 'proposal-old',
      'activity': 'watch',
      'startsAt': start.toIso8601String(),
      'proposedBy': 'partner',
      'status': 'pending',
    };
    (String, String)? requested;
    await tester.pumpWidget(MaterialApp(
      theme: buildPairzeeTheme(Brightness.light),
      home: Scaffold(
        body: NextHangoutCard(
          appState: app,
          pairId: 'pair-a',
          userId: 'me',
          load: (_) async => plan,
          accept: (pair, id) async {
            requested = (pair, id);
            return {...plan, 'id': 'confirmed-new', 'status': 'accepted'};
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Your pair suggested this time'), findsOneWidget);
    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(requested, ('pair-a', 'proposal-old'));
    expect(find.text('Confirmed'), findsOneWidget);
    expect(find.text('Accept'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('old server is quiet and offline failure can be retried',
      (tester) async {
    final app = AppState()
      ..user = UserMe.fromJson({'id': 'me', 'pairId': 'pair-a'});
    addTearDown(app.dispose);
    int attempts = 0;
    Future<void> show(String mode) async {
      await tester.pumpWidget(MaterialApp(
        theme: buildPairzeeTheme(Brightness.light),
        home: Scaffold(
          body: NextHangoutCard(
            key: ValueKey(mode),
            appState: app,
            pairId: 'pair-a',
            userId: 'me',
            load: (_) async {
              if (mode == 'old') throw ApiError('Not found', statusCode: 404);
              if (attempts++ == 0) throw ApiError('Cannot reach Pairzee');
              return null;
            },
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    await show('old');
    expect(find.text('Next Hangout'), findsNothing);
    await show('offline');
    expect(find.text('Could not refresh your hangout. Try again.'), findsOneWidget);
    await tester.tap(find.byTooltip('Refresh hangout'));
    await tester.pumpAndSettle();
    expect(find.text('Suggest a time'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('stale hangout notices do not open another Pair Space',
      (tester) async {
    final app = AppState(loadCurrentNotifications: () async => (
      unread: 2,
      items: const [
        NotificationDto(
          id: 'old', type: 'system', readAt: null, createdAt: '',
          actor: {'name': 'Former pair'},
          data: {'event': 'pair_hangout', 'pairId': 'pair-old', 'message': 'Old hangout'},
        ),
        NotificationDto(
          id: 'new', type: 'system', readAt: null, createdAt: '',
          actor: {'name': 'Current pair'},
          data: {'event': 'pair_hangout', 'pairId': 'pair-a', 'message': 'Current hangout'},
        ),
      ],
    ))
      ..booted = true
      ..user = UserMe.fromJson({'id': 'me', 'onboarded': true, 'pairId': 'pair-a'});
    addTearDown(app.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: buildPairzeeTheme(Brightness.light),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () { showNotificationsSheet(context, app); },
            child: const Text('Open inbox'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Open inbox'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Old hangout'));
    await tester.pumpAndSettle();
    expect(app.activeTab, 0);
    expect(find.text('Notifications'), findsOneWidget);
    await tester.tap(find.text('Current hangout'));
    await tester.pumpAndSettle();
    expect(app.activeTab, 1);
    expect(find.text('Notifications'), findsNothing);
  });
}
