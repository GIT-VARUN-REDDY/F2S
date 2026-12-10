import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

void main() {
  for (final reduce in [false, true]) {
    testWidgets('glass reacts immediately and settles; reduced motion=$reduce',
        (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: reduce);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      var actions = 0;
      await tester.pumpWidget(MaterialApp(
        theme: buildPairzeeTheme(Brightness.dark),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 220,
              child: PairzeeGradientButton(
                label: 'Continue',
                onPressed: () => actions++,
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Continue'));
      expect(actions, 1, reason: 'The wave should not delay navigation.');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 95));
      expect(tester.hasRunningAnimations, !reduce);
      await tester.pump(const Duration(milliseconds: 380));
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('travelling glass briefly stretches then returns to rest',
      (tester) async {
    final tab = ValueNotifier<int>(0);
    addTearDown(tab.dispose);
    const marker = ValueKey('indicator');
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: ValueListenableBuilder<int>(
          valueListenable: tab,
          builder: (context, value, _) => LiquidPill(
            selection: value,
            child: const SizedBox(key: marker, width: 100, height: 38),
          ),
        ),
      ),
    ));
    final before = tester.getRect(find.byKey(marker));
    tab.value = 1;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.getRect(find.byKey(marker)).width,
        greaterThan(before.width + 5));
    await tester.pump(const Duration(milliseconds: 180));
    expect(tester.getRect(find.byKey(marker)), before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('native Material glass wave completes after a fast double tap',
      (tester) async {
    var actions = 0;
    await tester.pumpWidget(MaterialApp(
      theme: buildPairzeeTheme(Brightness.light),
      home: Scaffold(
        body:
            TextButton(onPressed: () => actions++, child: const Text('Apply')),
      ),
    ));
    await tester.tap(find.text('Apply'));
    await tester.pump(const Duration(milliseconds: 55));
    await tester.tap(find.text('Apply'));
    expect(actions, 2);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 360));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
