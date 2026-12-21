import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/pair/vibe_together.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

void main() {
  test('missing, unknown and legacy moods have safe suggestions', () {
    expect(vibeSuggestions(null, null).first, VibeActivity.draw);
    expect(vibeSuggestions('unknown', null).first, VibeActivity.draw);
    expect(vibeSuggestions('watch', 'calm').first, VibeActivity.watch);
  });

  test(
    'the same moods rank symmetrically and balance very different energy',
    () {
      final order = vibeSuggestions('play', 'sad');
      expect(order, vibeSuggestions('sad', 'play'));
      expect(order.first, isNot(VibeActivity.games));
      expect(order.toSet(), VibeActivity.values.toSet());
      expect(vibeSuggestions('excited', 'happy').first, VibeActivity.games);
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets(
      'compact ${brightness.name}: browse, dismiss and go to activity',
      (tester) async {
        tester.view.physicalSize = const Size(320, 560);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final selected = <VibeActivity>[];
        await tester.pumpWidget(
          MaterialApp(
            theme: buildPairzeeTheme(brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(1.55)),
              child: child!,
            ),
            home: Scaffold(
              body: Center(
                child: VibeTogetherButton(
                  myMood: 'happy',
                  onSelected: selected.add,
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Vibe Together'));
        await tester.pumpAndSettle();
        expect(
          find.text('An idea based on your current mood.'),
          findsOneWidget,
        );
        expect(find.text('Play a quick round'), findsOneWidget);
        await tester.ensureVisible(find.text('Try another idea'));
        await tester.tap(find.text('Try another idea'));
        await tester.pumpAndSettle();
        expect(find.text('Make a little doodle'), findsOneWidget);
        expect(find.text('Sad'), findsNothing);
        await tester.ensureVisible(find.text('Pick my mood'));
        await tester.tap(find.text('Pick my mood'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Sad'));
        await tester.tap(find.text('Sad'));
        await tester.pumpAndSettle();
        expect(find.text('My mood: Sad'), findsOneWidget);
        expect(find.text('Start a gentle conversation'), findsOneWidget);
        expect(selected, isEmpty);
        await tester.ensureVisible(find.byTooltip('Close Vibe Together'));
        await tester.tap(find.byTooltip('Close Vibe Together'));
        await tester.pumpAndSettle();
        expect(selected, isEmpty);
        await tester.tap(find.text('Vibe Together'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Open Games'));
        await tester.tap(find.text('Open Games'));
        await tester.pumpAndSettle();
        expect(selected, [VibeActivity.games]);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
