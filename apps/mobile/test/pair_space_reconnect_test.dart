import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/pair/whiteboard_tab.dart';
import 'package:pairzee/theme/pairzee_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

UserMe makeUser([String? pairId]) =>
    UserMe.fromJson({'id': 'me', 'onboarded': true, 'pairId': pairId});
PairDto makePair(String id) => PairDto.fromJson({
      'id': id,
      'partner': {'id': 'friend', 'name': 'Nila'}
    }, 'me');

class TestDrawApp extends AppState {
  final requests = <Completer<List<Map<String, dynamic>>>>[];
  final emissions = <String>[];
  bool connected = true;

  void connection(bool value) {
    connected = value;
    notifyListeners();
  }

  @override
  bool get drawConnected => connected;

  @override
  Future<List<Map<String, dynamic>>> syncDrawBoard() {
    final result = Completer<List<Map<String, dynamic>>>();
    requests.add(result);
    return result.future;
  }

  @override
  bool sendDrawEvent(String event, [Map<String, dynamic>? payload]) {
    emissions.add(event);
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a missed pairing event is restored even if the cached user is unpaired',
      () async {
    final app = AppState(
      loadCurrentPair: (_) async => makePair('new'),
      loadCurrentNotifications: () async =>
          (items: <NotificationDto>[], unread: 2),
    )..user = makeUser();
    await app.refreshPairSpace();
    expect(app.user!.pairId, 'new');
    expect(app.pair!.id, 'new');
    expect(app.unreadNotifs, 2);
  });

  test('outage preserves the known pair; explicit unpair clears it', () async {
    var fail = true;
    final app = AppState(loadCurrentPair: (_) async {
      if (fail) throw StateError('offline');
      return null;
    })
      ..user = makeUser('old')
      ..pair = makePair('old');
    await app.loadPair();
    expect(app.pair?.id, 'old');
    expect(app.user!.pairId, 'old');
    expect(app.pairRefreshError, isNotNull);
    fail = false;
    await app.loadPair();
    expect(app.pair, isNull);
    expect(app.user!.pairId, isNull);
    expect(app.pairRefreshError, isNull);
  });

  test('an older response cannot overwrite a more recent pair refresh',
      () async {
    final first = Completer<PairDto?>();
    var calls = 0;
    final app = AppState(
        loadCurrentPair: (_) =>
            ++calls == 1 ? first.future : Future.value(makePair('latest')))
      ..user = makeUser('older');
    final pending = app.loadPair();
    await app.loadPair();
    first.complete(makePair('outdated'));
    await pending;
    expect(app.pair?.id, 'latest');
  });

  testWidgets(
      'Draw blocks edits offline and until the newest snapshot succeeds',
      (tester) async {
    final app = TestDrawApp()..user = makeUser('room');
    await tester.pumpWidget(MaterialApp(
      theme: buildPairzeeTheme(Brightness.light),
      home: Scaffold(
          body: SingleChildScrollView(child: WhiteboardTab(appState: app))),
    ));
    final undo = find.byWidgetPredicate((w) => w is IconButton && w.tooltip == 'Undo');
    final clear = find.byWidgetPredicate((w) => w is IconButton && w.tooltip == 'Clear canvas');
    expect(app.requests, hasLength(1));
    expect(tester.widget<IconButton>(undo).onPressed, isNull);

    app.connection(false);
    await tester.pump();
    expect(find.text('Draw is offline. Editing is paused.'), findsOneWidget);
    expect(tester.widget<IconButton>(clear).onPressed, isNull);
    app.connection(true);
    await tester.pump();
    expect(app.requests, hasLength(2));
    app.requests[0].complete([]);
    await tester.pump();
    expect(tester.widget<IconButton>(undo).onPressed, isNull);

    app.requests[1].completeError(StateError('connection failed'));
    await tester.pumpAndSettle();
    expect(find.text('Could not restore Draw.'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(app.requests, hasLength(3));
    app.requests[2].complete([]);
    await tester.pumpAndSettle();
    await tester.tap(undo);
    expect(app.emissions, ['board:undo']);

    app.connection(false);
    await tester.pump();
    await tester.tap(clear);
    expect(app.emissions, ['board:undo']);
  });
}
