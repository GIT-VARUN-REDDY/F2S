import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/pair/chess_piece.dart';
import 'package:pairzee/features/pair/games_hub.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

void main() {
  void usePhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Finder square(String s) => find.byKey(ValueKey('chess-$s'));
  Finder hint(String s, {bool capture = false}) =>
      find.byKey(ValueKey('chess-${capture ? 'capture' : 'hint'}-$s'));

  Future<void> render(
    WidgetTester t, {
    required String fen,
    required Map<String, List<String>> legal,
    String turn = 'w',
    int me = 0,
    bool draw = false,
    void Function(Map<String, dynamic>)? onMove,
  }) async {
    await t.pumpWidget(MaterialApp(
      theme: buildPairzeeTheme(Brightness.light),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(
            child: PairzeeGameBoard(
              type: 'chess',
              state: {'fen': fen, 'turn': turn, 'legal': legal, 'draw': draw},
              me: me,
              onMove: onMove ?? (_) {},
              onPongInput: (_) {},
            ),
          ),
        ),
      ),
    ));
    await t.pumpAndSettle();
  }

  testWidgets(
      'shows the complete legal set including capture, then updates on selection and turn',
      (t) async {
    usePhone(t);
    const fen = 'r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1';
    const legal = {
      'a1': ['a2', 'a3', 'a4', 'a5', 'a6', 'a7', 'a8', 'b1', 'c1', 'd1'],
      'e1': ['d1', 'd2', 'e2', 'f1', 'f2', 'g1', 'c1']
    };
    final selected = <Map<String, dynamic>>[];
    await render(t, fen: fen, legal: legal, onMove: selected.add);
    final white = t.widget<ChessPiece>(
        find.descendant(of: square('a1'), matching: find.byType(ChessPiece)));
    final black = t.widget<ChessPiece>(
        find.descendant(of: square('a8'), matching: find.byType(ChessPiece)));
    expect(white.kind, black.kind);
    expect(white.white, isTrue);
    expect(black.white, isFalse);
    await t.tap(square('a1'));
    await t.pump();
    for (final sq in legal['a1']!) {
      expect(hint(sq, capture: sq == 'a8'), findsOneWidget);
    }
    expect(hint('b2'), findsNothing);
    expect(find.text('10 legal moves · Ring marks a capture'), findsOneWidget);
    await t.tap(square('e1'));
    await t.pump();
    expect(hint('g1'), findsOneWidget, reason: 'Kingside castle');
    expect(hint('c1'), findsOneWidget, reason: 'Queenside castle');
    expect(hint('a8', capture: true), findsNothing);
    await render(t, fen: fen, legal: legal, turn: 'b');
    expect(hint('g1'), findsNothing);
    await render(t, fen: fen, legal: legal, onMove: selected.add);
    expect(hint('g1'), findsNothing, reason: 'Old hints should not reappear');
    await t.tap(square('a1'));
    await t.pump();
    await t.tap(square('a8'));
    await t.pump();
    expect(selected, [
      {'from': 'a1', 'to': 'a8'}
    ]);
  });

  testWidgets(
      'distinguishes en passant, deduplicates promotions and keeps all four choices',
      (t) async {
    usePhone(t);
    final selected = <Map<String, dynamic>>[];
    await render(t,
        fen: '4k3/1P6/8/3pP3/8/8/8/4K3 w - d6 0 1',
        legal: const {
          'e5': ['e6', 'd6'],
          'b7': ['b8', 'b8', 'b8', 'b8']
        },
        onMove: selected.add);
    await t.tap(square('e5'));
    await t.pump();
    expect(hint('e6'), findsOneWidget);
    expect(hint('d6', capture: true), findsOneWidget);
    await t.tap(square('b7'));
    await t.pump();
    expect(find.text('1 legal move'), findsOneWidget);
    await t.tap(square('b8'));
    await t.pumpAndSettle();
    for (final name in ['queen', 'rook', 'bishop', 'knight']) {
      expect(find.text(name), findsOneWidget);
    }
    await t.tap(find.text('knight'));
    await t.pumpAndSettle();
    expect(selected, [
      {'from': 'b7', 'to': 'b8', 'promotion': 'n'}
    ]);
  });

  testWidgets(
      'rotated black view marks legal squares and suppresses them when game ends',
      (t) async {
    usePhone(t);
    const fen = '4k3/4p3/8/8/8/8/8/4K3 b - - 0 1';
    const legal = {
      'e7': ['e5', 'e6']
    };
    await render(t, fen: fen, legal: legal, turn: 'b', me: 1);
    await t.tap(square('e7'));
    await t.pump();
    expect(hint('e5'), findsOneWidget);
    expect(hint('e6'), findsOneWidget);
    expect(t.getCenter(square('e7')).dy,
        greaterThan(t.getCenter(square('e5')).dy));
    await t.tap(square('e8'));
    await t.pump();
    expect(find.text('No legal moves for this king'), findsOneWidget);
    await render(t, fen: fen, legal: legal, turn: 'b', me: 1, draw: true);
    await t.tap(square('e7'), warnIfMissed: false);
    await t.pump();
    expect(hint('e5'), findsNothing);
  });
}
