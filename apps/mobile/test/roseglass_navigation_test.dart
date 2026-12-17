import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/shell/roseglass_navigation.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

Widget navigation({
  required int index,
  bool paired = false,
  bool reduced = false,
  ValueChanged<int>? onSelect,
}) =>
    MaterialApp(
      theme: buildPairzeeTheme(Brightness.light),
      home: Scaffold(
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
    );

void main() {
  final pill = find.byKey(const ValueKey('roseglass-nav-indicator'));

  testWidgets('a tab change glides the same pill across intermediate positions',
      (tester) async {
    await tester.pumpWidget(navigation(index: 0));
    final first = tester.getCenter(pill).dx;
    await tester.pumpWidget(navigation(index: 2));
    await tester.pump(const Duration(milliseconds: 120));
    final middle = tester.getCenter(pill).dx;
    expect(middle, greaterThan(first));
    expect(middle, lessThan(first + 200));
    await tester.pumpAndSettle();
    expect(tester.getCenter(pill).dx, closeTo(first + 200, 0.01));
    expect(tester.widget<DecoratedBox>(pill).decoration,
        isA<BoxDecoration>().having((d) => d.boxShadow, 'shadows', isNull));
  });

  testWidgets('paired mode retains original tab indices and honors reduced motion',
      (tester) async {
    int? selected;
    await tester.pumpWidget(navigation(index: 1, paired: true, reduced: true,
        onSelect: (value) => selected = value));
    final first = tester.getCenter(pill).dx;
    expect(find.text('Discover'), findsNothing);
    expect(find.text('Pair Space'), findsOneWidget);
    await tester.tap(find.text('Profile'));
    expect(selected, 2);
    await tester.pumpWidget(navigation(index: 2, paired: true, reduced: true));
    await tester.pump();
    expect(tester.getCenter(pill).dx, closeTo(first + 150, 0.01));
  });
}
