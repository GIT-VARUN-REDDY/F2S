import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/core/your_turn_round.dart';
import 'package:pairzee/features/pair/your_turn/your_turn_card.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

const prompt = 'Draw your half of an imaginary little house.';
const day = '2026-12-20';
const pairId = 'pair-a';
final drawing = YourTurnDrawing([
  [const Offset(.1, .1), const Offset(.8, .2), const Offset(.6, .6)],
]);

YourTurnRound round({
  bool own = false,
  bool partner = false,
  YourTurnDrawing? ownDrawing,
  bool unsolicitedPartner = false,
}) => YourTurnRound(
  pairId: pairId,
  day: day,
  prompt: prompt,
  submitted: own,
  partnerSubmitted: partner,
  ownDrawing: ownDrawing,
  partnerDrawing: (own && partner) || unsolicitedPartner ? drawing : null,
);

void main() {
  test('combined canvas maps left and right without altering original points', () {
    final left = YourTurnDrawing([[const Offset(0, .5), const Offset(1, .5)]]);
    final right = YourTurnDrawing([[const Offset(0, .5), const Offset(1, .5)]]);
    final composed = combineYourTurnHalves(left, right);
    expect(composed[0], [const Offset(0, .5), const Offset(.5, .5)]);
    expect(composed[1], [const Offset(.5, .5), const Offset(1, .5)]);
    expect(left.strokes.single.last, const Offset(1, .5));
    expect(right.strokes.single.first, const Offset(0, .5));
  });

  test('ignores unsolicited partner artwork before both submissions', () {
    final r = YourTurnRound.fromEnvelope({
      'data': {
        'pairId': pairId,
        'day': day,
        'prompt': prompt,
        'submitted': false,
        'partnerSubmitted': true,
        'ownDrawing': null,
        'partnerDrawing': drawing.toJson(),
      },
    });
    expect(r.partnerSubmitted, isTrue);
    expect(r.partnerDrawing, isNull);
    expect(r.canReveal, isFalse);
    expect(
      YourTurnDrawing.fromJson({
        'strokes': [
          {
            'points': [
              [1.1, 0],
            ],
          },
        ],
      }),
      isNull,
    );
  });

  testWidgets('draw and submit first, then reveal both on refresh at 320dp', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final app = AppState()
      ..user = UserMe.fromJson({'id': 'one', 'name': 'Nila', 'pairId': pairId})
      ..pair = PairDto.fromJson({
        'id': pairId,
        'partner': {'id': 'two', 'name': 'Anya'},
      }, 'one');
    var current = round(unsolicitedPartner: true);
    var sends = 0;
    final submitting = Completer<YourTurnRound>();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildPairzeeTheme(Brightness.dark),
        home: Scaffold(
          body: SingleChildScrollView(
            child: YourTurnCard(
              appState: app,
              load: (_) async => current,
              submit: (actualPair, actualDay, submitted) {
                sends++;
                expect(actualPair, pairId);
                expect(actualDay, day);
                expect(submitted.strokes.single, hasLength(greaterThan(1)));
                for (final p in submitted.strokes.expand((s) => s)) {
                  expect(p.dx, inInclusiveRange(0, 1));
                  expect(p.dy, inInclusiveRange(0, 1));
                }
                return submitting.future;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(prompt), findsOneWidget);
    expect(find.text('Their half'), findsNothing);
    await tester.tap(find.text('Draw my half'));
    await tester.pumpAndSettle();
    final canvas = find.byKey(const ValueKey('your-turn-canvas'));
    final pad = tester.getRect(canvas);
    await tester.timedDragFrom(
      pad.topLeft + const Offset(16, 16),
      const Offset(120, 90),
      const Duration(milliseconds: 220),
    );
    await tester.pump();
    await tester.tap(find.text('Send my half'));
    await tester.pump();
    expect(sends, 1);
    expect(find.text('Their half'), findsNothing);
    submitting.complete(
      round(own: true, ownDrawing: drawing, unsolicitedPartner: true),
    );
    await tester.pumpAndSettle();
    expect(find.text('Your half'), findsOneWidget);
    expect(find.text('Their half'), findsNothing);
    current = round(own: true, partner: true, ownDrawing: drawing);
    await tester.tap(find.text('Check again'));
    await tester.pumpAndSettle();
    expect(find.text('Both halves are ready'), findsOneWidget);
    expect(find.text('Their half'), findsNothing);
    expect(find.byKey(const ValueKey('your-turn-combined-reveal')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    app.dispose();
  });
}
