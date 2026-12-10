import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/pair/pending_pair_requests.dart';

void main() {
  testWidgets('pending request is actionable with no stored notification',
      (tester) async {
    final app = AppState()..user = UserMe.fromJson({'id': 'me'});
    var declined = '';
    Future<List<Map<String, dynamic>>> load() async => [
          if (declined.isEmpty)
            {
              'id': 'old-request',
              'direction': 'incoming',
              'createdAt': '2025-01-01T00:00:00Z',
              'user': {'name': 'Sample profile'},
            },
          {
            'id': 'sent',
            'direction': 'outgoing',
            'user': {'name': 'Outgoing profile'}
          },
        ];

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: PendingPairRequests(
        appState: app,
        loadRequests: load,
        declineRequest: (id) async => declined = id,
      ),
    )));
    await tester.pumpAndSettle();
    expect(app.notifications, isEmpty);
    expect(find.text('Sample profile'), findsOneWidget);
    expect(find.text('Outgoing profile'), findsNothing);
    await tester.tap(find.text('Decline'));
    await tester.pumpAndSettle();
    expect(declined, 'old-request');
    expect(find.text('No pending requests.'), findsOneWidget);
  });
}
