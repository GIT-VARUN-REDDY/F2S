import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/shell/roseglass_navigation.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

Widget navigation({
  required int index,
  bool paired = false,
  bool reduced = false,
  Brightness brightness = Brightness.light,
  TextDirection direction = TextDirection.ltr,
  ValueChanged<int>? onSelect,
}) =>
    MaterialApp(
      theme: buildPairzeeTheme(brightness),
      home: Directionality(
        textDirection: direction,
        child: Scaffold(
        body: Center(
          child: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: SizedBox(
              width: 300,
              child: RoseglassNavigation(
                index: index,
                hasUnreadChat: true,
                showDiscover: !paired,
                onSelect: onSelect ?? (_) {},
              ),
            ),
          ),
        ),
        ),
      ),
    );

void main() {
  final pill = find.byKey(const ValueKey('roseglass-nav-indicator'));

  for (final brightness in Brightness.values) {
    testWidgets('one shadowless pill glides and retargets in ${brightness.name}',
        (tester) async {
      await tester.pumpWidget(navigation(index: 0, brightness: brightness));
      final initial = tester.getRect(pill);
      final decoration = tester.widget<DecoratedBox>(pill).decoration as BoxDecoration;
      expect(decoration.boxShadow, isNull);
      expect(decoration.border, isNotNull);
      expect(initial.width, lessThan(100));

      await tester.pumpWidget(navigation(index: 2, brightness: brightness));
      await tester.pump(const Duration(milliseconds: 65));
      final moving = tester.getRect(pill);
      expect(moving.center.dx, greaterThan(initial.center.dx));
      expect(moving.center.dx, lessThan(initial.center.dx + 200));
      expect(moving.size, initial.size);

      // Retarget before settling; the pill must not jump to either tab.
      await tester.pumpWidget(navigation(index: 0, brightness: brightness));
      expect(tester.getRect(pill).center.dx, closeTo(moving.center.dx, .01));
      await tester.pump(const Duration(milliseconds: 65));
      expect(tester.getCenter(pill).dx, lessThan(moving.center.dx));
      await tester.pumpAndSettle();
      expect(tester.getRect(pill), initial);

      await tester.pumpWidget(navigation(index: 2, brightness: brightness));
      await tester.pumpAndSettle();
      expect(tester.getCenter(pill).dx, closeTo(initial.center.dx + 200, .01));
      expect(pill, findsOneWidget);
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('paired capsule aligns icons beside labels in ${brightness.name}',
        (tester) async {
      await tester.pumpWidget(navigation(
        index: 1, paired: true, brightness: brightness,
      ));
      final label = tester.getCenter(find.text('Pair Space'));
      final icon = tester.getCenter(find.byIcon(Icons.link_rounded));
      expect(icon.dx, lessThan(label.dx));
      expect(icon.dy, closeTo(label.dy, 1.5));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('indicator follows logical slots in RTL', (tester) async {
    await tester.pumpWidget(navigation(index: 0, direction: TextDirection.rtl));
    final right = tester.getCenter(pill).dx;
    await tester.pumpWidget(navigation(index: 2, direction: TextDirection.rtl));
    await tester.pumpAndSettle();
    expect(tester.getCenter(pill).dx, closeTo(right - 200, .01));
  });

  testWidgets('keyboard activation keeps the original tab id', (tester) async {
    final selected = <int>[];
    await tester.pumpWidget(navigation(index: 0, onSelect: selected.add));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(selected, [1]);
  });

  testWidgets('paired mode retains original tab indices and honors reduced motion',
      (tester) async {
    int? selected;
    await tester.pumpWidget(navigation(index: 1, paired: true, reduced: true,
        onSelect: (value) => selected = value));
    final first = tester.getCenter(pill).dx;
    expect(find.text('Discover'), findsNothing);
    expect(find.text('Pair Space'), findsOneWidget);
    await tester.tap(find.text('Settings'));
    expect(selected, 2);
    await tester.pumpWidget(navigation(index: 2, paired: true, reduced: true));
    await tester.pump();
    expect(tester.getCenter(pill).dx, closeTo(first + 150, 0.01));
  });
}
