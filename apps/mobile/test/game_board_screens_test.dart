import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/pair/games_hub.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

const titles = {
  'tictactoe': 'Tic-Tac-Toe',
  'connect4': 'Connect 4',
  'chess': 'Chess',
  'pong': 'Pong',
  'reversi': 'Reversi',
  'checkers': 'Checkers',
  'dots': 'Dots & Boxes',
  'mancala': 'Mancala',
  'battleship': 'Battleship',
};
const touchKeys = {
  'tictactoe': ['ttt-4'],
  'connect4': ['connect4-3'],
  'chess': ['chess-e2', 'chess-e4'],
  'reversi': ['reversi-19'],
  'checkers': ['checkers-40', 'checkers-33'],
  'dots': ['dots-h-0'],
  'mancala': ['mancala-0'],
  'battleship': ['battleship-0'],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final fixtures = (jsonDecode(File('test/fixtures/pair-space-moves.json').readAsStringSync())
      as Map<String, dynamic>);

  setUpAll(() async {
    final artifacts = File(Platform.resolvedExecutable).parent.parent.parent;
    final fontDir = '${artifacts.path}/material_fonts';
    final regular = File('$fontDir/Roboto-Regular.ttf');
    if (regular.existsSync()) {
      final roboto = FontLoader('Roboto');
      for (final weight in ['Regular', 'Medium', 'Bold', 'Black']) {
        final bytes = await File('$fontDir/Roboto-$weight.ttf').readAsBytes();
        roboto.addFont(Future.value(ByteData.sublistView(bytes)));
      }
      await roboto.load();
      final icons = FontLoader('MaterialIcons')
        ..addFont(File('$fontDir/MaterialIcons-Regular.otf').readAsBytes()
            .then((data) => ByteData.sublistView(data)));
      await icons.load();
    }
    final pieces = File('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf');
    if (pieces.existsSync()) {
      final symbols = FontLoader('DejaVu Sans')
        ..addFont(pieces.readAsBytes().then((data) => ByteData.sublistView(data)));
      await symbols.load();
    }
  });

  for (final MapEntry(key: type, value: name) in titles.entries) {
    const scoreLabels = {
      'tictactoe': 'Round wins', 'connect4': 'Round wins', 'chess': 'Round wins',
      'pong': 'Points', 'reversi': 'Discs on board', 'checkers': 'Pieces left',
      'dots': 'Boxes claimed', 'mancala': 'Stones in store', 'battleship': 'Enemy ships sunk',
    };
    testWidgets('$name sends the real move and draws the accepted server state', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final fixture = fixtures[type] as Map<String, dynamic>;
      final me = fixture['me'] as int;
      final move = fixture['move'] as Map<String, dynamic>;
      final before = fixture['before'] as Map<String, dynamic>;
      final after = fixture['after'] as Map<String, dynamic>;
      final sent = <Map<String, dynamic>>[];
      final input = <int>[];
      final surface = GlobalKey();

      Future<void> draw(Map<String, dynamic> state, {required bool accepted}) async {
        final turn = type == 'chess' ? (state['turn'] == 'w' ? 0 : 1) : state['turn'];
        await tester.pumpWidget(RepaintBoundary(
          key: surface,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildPairzeeTheme(Platform.environment['PAIRZEE_GAME_DARK'] == '1'
                ? Brightness.dark : Brightness.light),
            home: Scaffold(
              appBar: AppBar(title: Text(name, style: const TextStyle(fontFamily: 'Roboto', fontWeight: FontWeight.w700))),
              body: SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(14),
                  child: LiquidGlassCard(
                    radius: 24,
                    solid: true,
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        Text(accepted
                          ? (type == 'pong' ? 'Paddle input applied' : (turn == me ? 'Your turn' : 'Partner’s turn'))
                          : 'Opening position'),
                        const SizedBox(height: 10),
                        PairzeeGameBoard(type: type, state: state, me: me,
                          partnerName: 'Nila',
                          round: 3,
                          series: const {'wins': [1, 0], 'draws': 1},
                          onMove: sent.add, onPongInput: input.add),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ));
        await tester.pump(const Duration(milliseconds: 350));
        expect(tester.takeException(), isNull);
      }

      Future<void> capture(String file) async {
        final output = Platform.environment['PAIRZEE_GAME_SCREENSHOTS'];
        if (output != null) {
          await tester.runAsync(() async {
            final view = surface.currentContext!.findRenderObject()! as RenderRepaintBoundary;
            final frame = await view.toImage(pixelRatio: 2);
            try {
              final data = await frame.toByteData(format: ui.ImageByteFormat.png);
              await Directory(output).create(recursive: true);
              await File('$output/$file.png').writeAsBytes(data!.buffer.asUint8List());
            } finally {
              frame.dispose();
            }
          });
        }
      }

      await draw(before, accepted: false);
      if (type == 'chess') {
        await tester.tap(find.byKey(const ValueKey('chess-e2')));
        await tester.pump();
        for (final target in ['e3', 'e4']) {
          expect(find.byKey(ValueKey('chess-hint-$target')), findsOneWidget);
        }
        await capture('chess-hints');
        await tester.tap(find.byKey(const ValueKey('chess-e2')));
        await tester.pump();
      }

      if (type == 'pong') {
        final gesture = await tester.startGesture(
          tester.getCenter(find.byKey(const ValueKey('pong-up'))),
        );
        await tester.pump(const Duration(milliseconds: 120));
        await gesture.up();
        expect(input, [move['dir'], 0]);
      } else {
        for (final key in touchKeys[type]!) {
          final finder = find.byKey(ValueKey(key));
          await tester.ensureVisible(finder);
          await tester.tap(finder);
          await tester.pump();
        }
        expect(sent, [move]);
      }
      await draw(after, accepted: true);
      expect(after, isNot(equals(before)));
      final panel = find.byKey(const ValueKey('game-score-panel'));
      expect(find.descendant(of: panel, matching: find.text(scoreLabels[type]!)), findsOneWidget);
      expect(tester.getTopLeft(panel).dy,
          greaterThan(tester.getBottomLeft(find.byKey(const ValueKey('game-play-area'))).dy));
      expect(tester.getCenter(find.byKey(const ValueKey('score-you'))).dx,
          lessThan(tester.getCenter(find.byKey(const ValueKey('score-partner'))).dx));
      if (type == 'tictactoe') {
        expect(find.descendant(of: find.byKey(const ValueKey('ttt-4')),
          matching: find.text('X')), findsOneWidget);
      }
      final afterTurn = type == 'chess' ? (after['turn'] == 'w' ? 0 : 1) : after['turn'];
      if (type != 'pong' && afterTurn != me) {
        final target = find.byKey(ValueKey(touchKeys[type]!.last));
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pump();
        expect(sent, [move], reason: 'Must not emit a second move on the partner’s turn');
      }
      if (Platform.environment['PAIRZEE_GAME_SCREENSHOTS'] != null) {
        await tester.ensureVisible(panel);
        await tester.pumpAndSettle();
        await capture(type);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
