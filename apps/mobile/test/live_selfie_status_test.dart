import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/api_client.dart';
import 'package:pairzee/features/profile/live_selfie_screen.dart';

void main() {
  testWidgets('only an acknowledged check shows the leave-and-return screen', (tester) async {
    var current = 'pending';
    Future<SelfieStatus> status(CancelTokenSource cancel, {String? id}) async => (
      state: current,
      id: 'abcdef012345abcdef012345',
      deadline: DateTime.utc(2026, 12, 15, 6, 45),
      message: current == 'retry' ? 'No result came back. This isn’t a rejection.' : null,
      user: null,
    );
    Widget verification() => MaterialApp(home: LiveSelfieScreen(loadStatus: status));

    await tester.pumpWidget(verification());
    await tester.pump();
    expect(find.text('Selfie check in progress'), findsOneWidget);
    expect(find.text('Done for now'), findsOneWidget);
    expect(find.text('Agree and open camera'), findsNothing);

    // Disposing the screen represents leaving; no camera or local job is reused.
    await tester.pumpWidget(const SizedBox.shrink());
    current = 'retry';
    await tester.pumpWidget(verification());
    await tester.pumpAndSettle();
    expect(find.text('No result came back. This isn’t a rejection.'), findsOneWidget);
    expect(find.text('Agree and open camera'), findsOneWidget);
    expect(find.text('Selfie check in progress'), findsNothing);
  });
}
