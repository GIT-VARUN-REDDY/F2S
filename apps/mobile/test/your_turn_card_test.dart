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
  YourTurnStreak? streak,
}) => YourTurnRound(
  pairId: pairId,
  day: day,
  prompt: prompt,
  submitted: own,
  partnerSubmitted: partner,
  streak: streak,
  ownDrawing: ownDrawing,
  partnerDrawing: (own && partner) || unsolicitedPartner ? drawing : null,
);

void main() {
  test(
    'combined canvas maps left and right without altering original points',
    () {
      final left = YourTurnDrawing([
        [const Offset(0, .5), const Offset(1, .5)],
      ]);
      final right = YourTurnDrawing([
        [const Offset(0, .5), const Offset(1, .5)],
      ]);
      final composed = combineYourTurnHalves(left, right);
      expect(composed[0], [const Offset(0, .5), const Offset(.5, .5)]);
      expect(composed[1], [const Offset(.5, .5), const Offset(1, .5)]);
      expect(left.strokes.single.last, const Offset(1, .5));
      expect(right.strokes.single.first, const Offset(0, .5));
    },
  );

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

  test(
    'streak metadata is server-owned, optional and consistent with both submissions',
    () {
      YourTurnRound parse(
        Object? streak, {
        bool own = false,
        bool partner = false,
      }) => YourTurnRound.fromEnvelope({
        'data': {
          'pairId': pairId,
          'day': day,
          'prompt': prompt,
          'submitted': own,
          'partnerSubmitted': partner,
          'ownDrawing': own ? drawing.toJson() : null,
          'partnerDrawing': partner ? drawing.toJson() : null,
          if (streak != null) 'streak': streak,
        },
      });

      expect(parse(null).streak, isNull);
      for (final bad in [
        {},
        {'currentDays': -1, 'bestDays': 0, 'completedToday': false},
        {'currentDays': 3, 'bestDays': 2, 'completedToday': false},
        {'currentDays': 3.5, 'bestDays': 4, 'completedToday': false},
        {'currentDays': 3, 'bestDays': 4, 'completedToday': 'false'},
        {'currentDays': 1, 'bestDays': 1, 'completedToday': true},
      ]) {
        expect(parse(bad).streak, isNull, reason: '$bad');
      }
      final gap = parse({
        'currentDays': 0,
        'bestDays': 8,
        'completedToday': false,
      });
      expect(gap.streak?.currentDays, 0);
      expect(gap.streak?.bestDays, 8);
      final waiting = parse({
        'currentDays': 3,
        'bestDays': 5,
        'completedToday': false,
      }, own: true);
      expect(waiting.streak?.currentDays, 3);
      expect(waiting.streak?.completedToday, isFalse);
      expect(waiting.partnerDrawing, isNull);
      final complete = parse(
        {'currentDays': 4, 'bestDays': 5, 'completedToday': true},
        own: true,
        partner: true,
      );
      expect(complete.streak?.currentDays, 4);
      expect(complete.streak?.completedToday, isTrue);
      expect(complete.canReveal, isTrue);
      expect(
        parse(
          {'currentDays': 0, 'bestDays': 5, 'completedToday': true},
          own: true,
          partner: true,
        ).streak,
        isNull,
      );
      expect(
        parse(
          {'currentDays': 3, 'bestDays': 5, 'completedToday': false},
          own: true,
          partner: true,
        ).streak,
        isNull,
      );
    },
  );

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
    expect(find.text('Today’s Task'), findsOneWidget);
    expect(find.byKey(const ValueKey('today-task-streak')), findsNothing);
    // Older servers remain fully functional without a fake zero-day streak.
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
      round(
        own: true,
        ownDrawing: drawing,
        unsolicitedPartner: true,
        streak: const YourTurnStreak(
          currentDays: 3,
          bestDays: 5,
          completedToday: false,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Your half'), findsOneWidget);
    expect(find.text('Their half'), findsNothing);
    expect(find.text('3-day streak'), findsOneWidget);
    expect(find.text('Finish together to add a day.'), findsOneWidget);
    expect(find.text('Today’s streak counted!'), findsNothing);
    current = round(
      own: true,
      partner: true,
      ownDrawing: drawing,
      streak: const YourTurnStreak(
        currentDays: 4,
        bestDays: 5,
        completedToday: true,
      ),
    );
    await tester.tap(find.text('Check again'));
    await tester.pumpAndSettle();
    expect(find.text('Both halves are ready'), findsOneWidget);
    expect(find.text('4-day streak'), findsOneWidget);
    expect(find.text('Today’s streak counted!'), findsOneWidget);
    expect(find.text('Their half'), findsNothing);
    expect(
      find.byKey(const ValueKey('your-turn-combined-reveal')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    app.dispose();
  });
}
