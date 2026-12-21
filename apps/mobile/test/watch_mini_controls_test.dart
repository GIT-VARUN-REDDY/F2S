import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/pair/watch_mini_controls.dart';

void main() {
  for (final width in [200.0, 244.0]) {
    testWidgets('mini controls fit and work separately at ${width}dp', (
      tester,
    ) async {
      final actions = <String>[];
      final timeline = find.byKey(const ValueKey('timeline'));
      Future<void> show(bool playing) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: width,
                height: width * 9 / 16,
                child: WatchMiniControls(
                  playing: playing,
                  onPlayPause: () => actions.add('transport'),
                  onBack: () => actions.add('back'),
                  onForward: () => actions.add('forward'),
                  onMaximize: () => actions.add('maximize'),
                  timeline: Slider(
                    key: const ValueKey('timeline'),
                    value: .3,
                    onChanged: (_) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await show(false);
      final expand = find.byTooltip('Expand preview');
      final play = find.byTooltip('Play video');
      expect(tester.getCenter(timeline).dy, tester.getCenter(expand).dy);
      expect(
        tester.getRect(timeline).right,
        lessThanOrEqualTo(tester.getRect(expand).left),
      );
      expect(tester.getRect(play).bottom, lessThan(tester.getRect(expand).top));
      for (final label in [
        'Back 10 seconds',
        'Play video',
        'Forward 10 seconds',
        'Expand preview',
      ]) {
        final action = find.byTooltip(label);
        expect(tester.getSize(action), const Size.square(48));
        await tester.tap(action);
      }
      expect(actions, ['back', 'transport', 'forward', 'maximize']);
      await show(true);
      expect(find.byTooltip('Pause video'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
