import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/pair/resume_chess_card.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

Map<String, dynamic> chess({
  String type = 'chess',
  String status = 'playing',
  String turn = 'w',
  String partner = 'friend',
  Object? winner,
}) => {
  'type': type,
  'status': status,
  'players': ['me', partner],
  'state': {'turn': turn, 'winner': winner, 'draw': false},
};

class _TestApp extends AppState {
  final states = StreamController<Map<String, dynamic>>.broadcast();
  final closes = StreamController<void>.broadcast();
  final invites = StreamController<Map<String, dynamic>>.broadcast();

  @override
  Stream<Map<String, dynamic>> get onGameState => states.stream;
  @override
  Stream<void> get onGameClosed => closes.stream;
  @override
  Stream<Map<String, dynamic>> get onGameInvite => invites.stream;

  void setConnection(bool value) {
    socketConnected = value;
    notifyListeners();
  }
}

void main() {
  late _TestApp app;
  late List<Completer<Map<dynamic, dynamic>?>> reads;
  late int openings;

  setUp(() {
    app = _TestApp()
      ..user = UserMe.fromJson({'id': 'me', 'pairId': 'pair'})
      ..pair = PairDto.fromJson({
        'id': 'pair',
        'partner': {'id': 'friend', 'name': 'Nila'},
      }, 'me')
      ..socketConnected = true;
    reads = [];
    openings = 0;
  });

  tearDown(() async {
    await app.states.close();
    await app.closes.close();
    await app.invites.close();
    app.dispose();
  });

  Widget screen({String pair = 'pair', String partner = 'friend'}) => MaterialApp(
    theme: buildPairzeeTheme(Brightness.light),
    home: Scaffold(
      body: ResumeChessCard(
        appState: app,
        pairId: pair,
        playerId: 'me',
        partnerId: partner,
        loadSnapshot: (_) {
          final read = Completer<Map<dynamic, dynamic>?>();
          reads.add(read);
          return read.future;
        },
        onResume: () => openings++,
      ),
    ),
  );

  testWidgets('restores unfinished chess and taps only navigate locally', (tester) async {
    await tester.pumpWidget(screen());
    expect(reads, hasLength(1));
    expect(find.text('Resume Chess'), findsNothing);
    reads.single.complete(chess());
    await tester.pumpAndSettle();

    expect(find.text('Your turn'), findsOneWidget);
    await tester.tap(find.text('Resume Chess'));
    expect(openings, 1);
    expect(reads, hasLength(1));

    app.states.add(chess(turn: 'b'));
    await tester.pumpAndSettle();
    expect(find.text('Waiting for your pair'), findsOneWidget);
    app.closes.add(null);
    await tester.pumpAndSettle();
    expect(find.text('Resume Chess'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('rejects finished or non-chess games and unrelated players', (tester) async {
    await tester.pumpWidget(screen());
    reads.single.complete(chess(status: 'over'));
    await tester.pumpAndSettle();
    for (final state in [
      chess(type: 'connect4'),
      chess(partner: 'outsider'),
      chess(winner: 0),
    ]) {
      app.states.add(state);
      await tester.pumpAndSettle();
      expect(find.text('Resume Chess'), findsNothing);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('ignores stale reads after reconnect, close, and scope changes', (tester) async {
    await tester.pumpWidget(screen());
    app.setConnection(false);
    await tester.pump();
    app.setConnection(true);
    await tester.pump();
    expect(reads, hasLength(2));
    reads[0].complete(chess());
    await tester.pumpAndSettle();
    expect(find.text('Resume Chess'), findsNothing);
    app.states.add(chess());
    await tester.pumpAndSettle();
    expect(find.text('Resume Chess'), findsOneWidget);
    app.closes.add(null);
    reads[1].complete(chess());
    await tester.pumpAndSettle();
    expect(find.text('Resume Chess'), findsNothing);

    app.user = UserMe.fromJson({'id': 'me', 'pairId': 'new'});
    app.pair = PairDto.fromJson({
      'id': 'new',
      'partner': {'id': 'new-friend', 'name': 'New friend'},
    }, 'me');
    await tester.pumpWidget(screen(pair: 'new', partner: 'new-friend'));
    expect(reads, hasLength(3));
    reads[2].complete(chess());
    await tester.pumpAndSettle();
    expect(find.text('Resume Chess'), findsNothing);
    expect(openings, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
