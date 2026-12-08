import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/pair/next_hangout_card.dart';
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
}
