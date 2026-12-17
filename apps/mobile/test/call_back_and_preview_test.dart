import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/calls/call_back_handler.dart';
import 'package:pairzee/features/calls/call_screen.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

void main() {
  testWidgets('Back minimizes an active call without popping its route', (tester) async {
    var minimized = false;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (context) {
        return TextButton(
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute(builder: (_) => StatefulBuilder(
              builder: (context, setState) => CallBackHandler(
                onBack: minimized ? null : () => setState(() => minimized = true),
                child: Scaffold(body: Text(minimized ? 'Minimized' : 'Active call')),
              ),
            )),
          ),
          child: const Text('Pair Space'),
        );
      }),
    ));
    await tester.tap(find.text('Pair Space'));
    await tester.pumpAndSettle();
    expect(find.text('Active call'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Minimized'), findsOneWidget);
    expect(find.text('Pair Space'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Pair Space'), findsOneWidget);
  });

  testWidgets('minimized video has no name strip or visible status', (tester) async {
    var restored = false;
    const previewKey = ValueKey('feed');
    await tester.pumpWidget(MaterialApp(
      theme: buildPairzeeTheme(Brightness.dark),
      home: Scaffold(
        body: PairzeeMinimizedCall(
          partnerName: 'Example Pair',
          photo: null,
          video: true,
          status: '1:23',
          preview: const ColoredBox(key: previewKey, color: Colors.blue),
          onRestore: () => restored = true,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(previewKey), findsOneWidget);
    expect(find.text('Example Pair'), findsNothing);
    expect(find.text('1:23'), findsNothing);
    await tester.tapAt(tester.getCenter(find.byKey(previewKey)));
    expect(restored, isTrue);
  });
}
