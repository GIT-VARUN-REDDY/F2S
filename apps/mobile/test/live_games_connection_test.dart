import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/pair/games_hub.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

class _GameAppState extends AppState {
  _GameAppState() {
    user = UserMe.fromJson({
      'id': 'me',
      'onboarded': true,
      'pairId': 'local-pair',
    });
  }

  var attempts = 0;
  final _resolved = StreamController<Map<String, dynamic>>.broadcast(sync: true);

  @override
  Stream<Map<String, dynamic>> get onGameInviteResolved => _resolved.stream;

  @override
  Future<void> connectSocket() async {
    attempts++;
  }

  void connectAndReceiveAuthoritativeEvent() {
    socketConnected = true;
    notifyListeners();
    _resolved.add({});
  }

  void disconnect() {
    socketConnected = false;
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(_resolved.close());
    super.dispose();
  }
}

Widget _subject(_GameAppState app) => MaterialApp(
      theme: buildPairzeeTheme(Brightness.light),
      home: Scaffold(body: SingleChildScrollView(child: GamesHub(appState: app))),
    );

void main() {
  const connecting = 'Connecting to Live Games';
  const disconnected = 'Live games are disconnected';

  testWidgets('initial connection and later reconnect show loading, not offline',
      (tester) async {
    final app = _GameAppState();
    addTearDown(app.dispose);
    await tester.pumpWidget(_subject(app));
    expect(app.attempts, 1);
    expect(find.text(connecting), findsOneWidget);
    expect(find.text(disconnected), findsNothing);

    app.connectAndReceiveAuthoritativeEvent();
    await tester.pump();
    expect(find.text('Play Together'), findsOneWidget);
    await tester.pump(const Duration(seconds: 13));
    expect(find.text(disconnected), findsNothing);

    app.disconnect();
    await tester.pump();
    expect(find.text(connecting), findsOneWidget);
    expect(app.attempts, 2);
    app.connectAndReceiveAuthoritativeEvent();
    await tester.pump();
    expect(find.text('Play Together'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('unavailable connection times out, then manual retry loads',
      (tester) async {
    final app = _GameAppState();
    addTearDown(app.dispose);
    await tester.pumpWidget(_subject(app));
    await tester.pump(const Duration(seconds: 11));
    expect(find.text(connecting), findsOneWidget);
    expect(find.text(disconnected), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(disconnected), findsOneWidget);
    expect(find.text(connecting), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(app.attempts, 2);
    expect(find.text(connecting), findsOneWidget);
    app.connectAndReceiveAuthoritativeEvent();
    await tester.pump();
    expect(find.text('Play Together'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
