import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/calls/incoming_call_slider.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

const handle = ValueKey('incoming-call-handle');
const track = ValueKey('incoming-call-track');

Color trackFill(WidgetTester tester) =>
    (tester.widget<AnimatedContainer>(find.byKey(track)).decoration!
            as BoxDecoration)
        .color!;

void main() {
  for (final theme in Brightness.values) {
    testWidgets('${theme.name}: previews before committing and resets safely', (
      tester,
    ) async {
      final actions = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: buildPairzeeTheme(theme),
          home: Scaffold(
            body: Center(
              child: IncomingCallSlider(
                video: true,
                onDecline: () => actions.add('decline'),
                onAccept: () => actions.add('accept'),
              ),
            ),
          ),
        ),
      );
      final neutral = trackFill(tester);
      final decoration =
          tester.widget<AnimatedContainer>(find.byKey(track)).decoration!
              as BoxDecoration;
      expect(decoration.border, isNull);
      final center = tester.getCenter(find.byKey(handle));

      await tester.tap(find.text('Decline'));
      await tester.tap(find.byKey(handle));
      expect(actions, isEmpty);
      final short = await tester.startGesture(center);
      await short.moveBy(const Offset(-62, 0));
      await tester.pump();
      expect(trackFill(tester).r, greaterThan(trackFill(tester).g));
      await short.up();
      await tester.pumpAndSettle();
      expect(trackFill(tester), neutral);
      expect(tester.getCenter(find.byKey(handle)), center);
      expect(actions, isEmpty);

      final cancelled = await tester.startGesture(center);
      await cancelled.moveBy(const Offset(-240, 0));
      await tester.pump();
      expect(trackFill(tester), const Color(0xFF932E4B));
      await cancelled.cancel();
      await tester.pumpAndSettle();
      expect(trackFill(tester), neutral);
      expect(actions, isEmpty);

      final green = await tester.startGesture(center);
      await green.moveBy(const Offset(240, 0));
      await tester.pump();
      expect(trackFill(tester), const Color(0xFF166148));
      expect(actions, isEmpty);
      await green.up();
      await tester.pumpAndSettle();
      expect(actions, ['accept']);
      await tester.drag(find.byKey(handle), const Offset(-460, 0));
      expect(actions, ['accept']);
    });
  }

  testWidgets('left releases decline and the next call resets the slider', (
    tester,
  ) async {
    final results = <String>[];
    Future<void> showSlider(int call, {required bool canAccept}) =>
        tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: IncomingCallSlider(
                  key: ValueKey(call),
                  video: false,
                  onDecline: () => results.add('declined call $call'),
                  onAccept: canAccept
                      ? () => results.add('accepted $call')
                      : null,
                ),
              ),
            ),
          ),
        );
    await showSlider(1, canAccept: true);
    await tester.drag(find.byKey(handle), const Offset(-240, 0));
    expect(results, ['declined call 1']);
    await showSlider(2, canAccept: false);
    await tester.drag(find.byKey(handle), const Offset(240, 0));
    expect(results, ['declined call 1']);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(results, ['declined call 1', 'declined call 2']);
  });
}
