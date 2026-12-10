import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/discover/discover_tutorial.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

void main() {
  for (final isDark in [false, true]) {
    testWidgets(
        'tutorial remains usable at 320dp with large text, dark=$isDark',
        (tester) async {
      tester.view.physicalSize = const Size(320, 460);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var step = 0;
      var underlyingTaps = 0;
      var dismissed = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildPairzeeTheme(isDark ? Brightness.dark : Brightness.light),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 460),
              textScaler: TextScaler.linear(1.6),
            ),
            child: Scaffold(
              body: StatefulBuilder(
                builder: (context, update) => Stack(
                  fit: StackFit.expand,
                  children: [
                    GestureDetector(
                      onTap: () => underlyingTaps++,
                      child: const ColoredBox(color: Colors.orange),
                    ),
                    if (!dismissed)
                      DiscoverTutorial(
                        step: step,
                        onDismiss: () => update(() => dismissed = true),
                        onBack: () => update(() => step--),
                        onNext: () => update(() {
                          if (step == 3) {
                            dismissed = true;
                          } else {
                            step++;
                          }
                        }),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final barrier = tester.widget<ModalBarrier>(
        find.byKey(const ValueKey('discover-tutorial-backdrop')),
      );
      expect((barrier.color!.a * 255).round(), 77);
      expect(barrier.dismissible, isFalse);
      await tester.tapAt(const Offset(4, 80));
      expect(underlyingTaps, 0);
      expect(find.text('Make Discover yours'), findsOneWidget);
      Future<void> press(String label) async {
        final button = find.text(label);
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      await press('Next');
      expect(find.text('Swipe at your pace'), findsOneWidget);
      await press('Back');
      expect(find.text('Make Discover yours'), findsOneWidget);
      await press('Next');
      await press('Next');
      await press('Next');
      expect(find.text('Send a pair request'), findsOneWidget);
      await press('Got it');
      expect(find.byType(DiscoverTutorial), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
