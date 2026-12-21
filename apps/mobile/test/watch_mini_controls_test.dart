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
  for (final expanded in [false, true]) {
    testWidgets(
        'Watch artwork reveals the same 3-second controls (fullscreen=$expanded)',
        (
      tester,
    ) async {
      final actions = <String>[];
      const preview = ValueKey('test-preview');
      final playback = find.byTooltip('Play video').hitTestable();
      final expand = find
          .byTooltip(expanded ? 'Return to Watch' : 'Full screen')
          .hitTestable();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: expanded ? 592 : 352,
              height: expanded ? 333 : 198,
              child: WatchTapControls(
                key: preview,
                artwork: const ColoredBox(color: Colors.deepPurple),
                controls: WatchMiniControls(
                  playing: false,
                  expanded: expanded,
                  maximizeTooltip: expanded ? 'Return to Watch' : 'Full screen',
                  onPlayPause: () => actions.add('play'),
                  onBack: () => actions.add('back'),
                  onForward: () => actions.add('forward'),
                  onMaximize: () => actions.add('expand'),
                  timeline: Slider(value: .3, onChanged: (_) {}),
                ),
              ),
            ),
          ),
        ),
      ));
      expect(playback, findsNothing);
      expect(expand, findsNothing);
      await tester
          .tapAt(tester.getTopLeft(find.byKey(preview)) + const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(playback, findsOneWidget);
      expect(expand, findsOneWidget);
      expect(
        tester.getCenter(expand).dy,
        tester.getCenter(find.byType(Slider)).dy,
      );
      await tester.tap(playback);
      expect(actions, ['play']);
      await tester.pump(const Duration(milliseconds: 2900));
      expect(expand, findsOneWidget);
      await tester.tap(expand);
      expect(actions, ['play', 'expand']);
      await tester.pump(const Duration(milliseconds: 3100));
      await tester.pumpAndSettle();
      expect(playback, findsNothing);
      expect(expand, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
