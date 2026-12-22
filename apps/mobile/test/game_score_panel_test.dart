import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/pair/game_score_panel.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

void main() {
  const cases = <(
    String,
    String,
    Map<String, dynamic>,
    Map<String, Object>?,
    String,
    String
  )>[
    (
      'tictactoe',
      'Round wins',
      {},
      {
        'wins': [3, 5],
        'draws': 1
      },
      '3',
      '5'
    ),
    (
      'connect4',
      'Round wins',
      {},
      {
        'wins': [0, 2],
        'draws': 0
      },
      '0',
      '2'
    ),
    (
      'chess',
      'Round wins',
      {'winner': 1},
      {
        'wins': [1, 2],
        'draws': 4
      },
      '1',
      '2'
    ),
    (
      'pong',
      'Points',
      {
        'score': [2, 6]
      },
      null,
      '2',
      '6'
    ),
    (
      'reversi',
      'Discs on board',
      {
        'counts': [4, 1]
      },
      null,
      '4',
      '1'
    ),
    (
      'checkers',
      'Pieces left',
      {
        'board': [
          null,
          {'p': 0, 'k': true},
          {'p': 0, 'k': false},
          {'p': 1, 'k': false},
          null
        ]
      },
      null,
      '2',
      '1'
    ),
    (
      'dots',
      'Boxes claimed',
      {
        'scores': [2, 3]
      },
      null,
      '2',
      '3'
    ),
    (
      'mancala',
      'Stones in store',
      {
        'pits': [4, 2, 0, 7, 4, 4, 10, 2, 0, 1, 4, 4, 3, 3]
      },
      null,
      '10',
      '3'
    ),
    (
      'battleship',
      'Enemy ships sunk',
      {
        'boards': [
          {
            'ships': [
              {'sunk': false},
              {'sunk': true},
              {'sunk': true},
              {'sunk': false}
            ]
          },
          {
            'ships': [
              {'sunk': false, 'cells': []},
              {'sunk': false, 'cells': []},
              {'sunk': true},
              {'sunk': false, 'cells': []}
            ]
          },
        ]
      },
      null,
      '1',
      '2'
    ),
    ('chess', 'Round result', {'draw': true}, null, 'Draw', 'Draw'),
    ('tictactoe', 'Round result', {'winner': 1}, null, 'Lost', 'Won'),
  ];

  for (final (type, title, state, series, p0, p1) in cases) {
    testWidgets('$type $title remains readable and follows the viewer',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const partnerName = 'LongPartnerNameForAccessibility';
      for (final brightness in Brightness.values) {
        for (final me in [0, 1]) {
          await tester.pumpWidget(MaterialApp(
            theme: buildPairzeeTheme(brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(2)),
              child: child!,
            ),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(24),
                child: GameScorePanel(
                    type: type,
                    state: state,
                    me: me,
                    partnerName: partnerName,
                    round: 4,
                    series: series),
              ),
            ),
          ));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.text(title), findsOneWidget);
          final you = tester
              .widget<Text>(find.byKey(const ValueKey('score-you-value')));
          final partner = tester
              .widget<Text>(find.byKey(const ValueKey('score-partner-value')));
          expect(you.data, me == 0 ? p0 : p1);
          expect(partner.data, me == 0 ? p1 : p0);
          final semantics =
              tester.getSemantics(find.byKey(const ValueKey('score-partner')));
          expect(semantics.label, contains(partnerName));
        }
      }
    });
  }
}
