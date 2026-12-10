import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/pair/pair_surface.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
        'pair tabs retain hit areas while gliding in ${brightness.name}',
        (tester) async {
      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      int selected = 0;
      var reduced = false;
      late StateSetter rebuild;
      await tester.pumpWidget(MaterialApp(
        theme: buildPairzeeTheme(brightness),
        home: Scaffold(
          body: StatefulBuilder(builder: (context, setState) {
            rebuild = setState;
            return MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: reduced,
                textScaler: TextScaler.linear(1.8),
              ),
              child: Align(
                alignment: Alignment.topCenter,
                child: PairActivityTabs(
                  selected: selected,
                  onSelected: (id) => setState(() => selected = id),
                ),
              ),
            );
          }),
        ),
      ));
      final games = tester.getTopLeft(find.text('Games'));
      await tester.tap(find.text('Watch'));
      await tester.pump();
      expect(selected, 3);
      final indicator = find.byType(AnimatedAlign);
      expect(tester.widget<AnimatedAlign>(indicator).duration,
          isNot(Duration.zero));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Games')), games);
      rebuild(() => reduced = true);
      await tester.pump();
      await tester.tap(find.text('Draw'));
      await tester.pump();
      expect(selected, 2);
      expect(tester.widget<AnimatedAlign>(indicator).duration, Duration.zero);
      expect(tester.takeException(), isNull);
    });
  }
}
