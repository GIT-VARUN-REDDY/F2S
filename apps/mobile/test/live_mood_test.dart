import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/profile/mood_card.dart';
import 'package:pairzee/theme/pairzee_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

UserMe own([String? mood, String pairId = 'pair-1']) => UserMe.fromJson({
      'id': 'me',
      'pairId': pairId,
      'mood': mood,
      'onboarded': true,
    });

PairDto pair([String? mood]) => PairDto.fromJson({
      'id': 'pair-1',
      'partner': {'id': 'partner', 'mood': mood},
    }, 'me');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
      'room events accept the partner, ignore other/malformed events, and clear',
      () {
    final app = AppState()..pair = pair('happy');
    app.receivePartnerMood({'userId': 'someone else', 'mood': 'sad'});
    app.receivePartnerMood({'userId': 'partner'});
    app.receivePartnerMood({'userId': 'partner', 'mood': 7});
    expect(app.pair?.partner.mood, 'happy');
    app.receivePartnerMood({'userId': 'partner', 'mood': 'sad'});
    expect(app.pair?.partner.mood, 'sad');
    app.receivePartnerMood({'userId': 'partner', 'mood': null});
    expect(app.pair?.partner.mood, isNull);
    expect(moodForId('play')?.label, 'Want to play');
  });

  test('a late pair refresh cannot restore a mood after a live clear',
      () async {
    final requested = Completer<PairDto?>();
    final app = AppState(loadCurrentPair: (_) => requested.future)
      ..user = own()
      ..pair = pair('happy');
    final refresh = app.loadPair();
    app.receivePartnerMood({'userId': 'partner', 'mood': null});
    requested.complete(pair('sad'));
    await refresh;
    expect(app.pair?.partner.mood, isNull);
  });

  test('a reconnect refresh restores a partner mood missed offline', () async {
    final app = AppState(
      loadCurrentPair: (_) async => pair('worried'),
      loadCurrentNotifications: () async => (items: <NotificationDto>[], unread: 0),
    )
      ..user = own()
      ..pair = pair('excited');
    await app.refreshPairSpace();
    expect(app.pair?.partner.mood, 'worried');
  });

  test(
      'optimistic save is single-flight, keeps newer pair info and rolls back failures',
      () async {
    final pending = <Completer<UserMe>>[];
    final app = AppState(saveMood: (_) {
      final result = Completer<UserMe>();
      pending.add(result);
      return result.future;
    })
      ..user = own('happy');

    final save = app.setMoodOptimistic('sad');
    expect(app.user?.mood, 'sad');
    expect(app.moodSaving, isTrue);
    await app.setMoodOptimistic('calm');
    expect(pending, hasLength(1));
    app.user = app.user!.withPairId('pair-2');
    pending.single.complete(own('sad'));
    await save;
    expect(app.user?.pairId, 'pair-2');
    expect(app.moodSaving, isFalse);
    final clear = app.setMoodOptimistic(null);
    expect(app.user?.mood, isNull);
    pending.last.completeError(StateError('offline'));
    await clear;
    expect(app.user?.mood, 'sad');
    expect(app.moodSaveError, contains('Try again'));
  });

  testWidgets(
      'compact reduced-motion picker selects and clears emotional moods',
      (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final requests = <String?>[];
    final app = AppState(saveMood: (mood) async {
      requests.add(mood);
      return own(mood);
    })
      ..user = own();

    await tester.pumpWidget(MaterialApp(
      theme: buildPairzeeTheme(Brightness.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home:
          Scaffold(body: SingleChildScrollView(child: MoodCard(appState: app))),
    ));
    expect(find.text('Want to play'), findsNothing);
    expect(find.text('Chilling'), findsNothing);
    expect(
        find.bySemanticsLabel('Mochi mood: No mood selected'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mood-sad')));
    await tester.pumpAndSettle();
    expect(requests, ['sad']);
    expect(find.bySemanticsLabel('Mochi mood: Sad'), findsOneWidget);
    expect(
        tester
            .widget<ChoiceChip>(find.byKey(const ValueKey('mood-sad')))
            .selected,
        isTrue);
    await tester.tap(find.text('Clear mood'));
    await tester.pumpAndSettle();
    expect(requests, ['sad', null]);
    expect(
        find.bySemanticsLabel('Mochi mood: No mood selected'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('mood updates silently while the save is pending and shows failures', (tester) async {
    final save = Completer<UserMe>();
    final app = AppState(saveMood: (_) => save.future)..user = own();
    await tester.pumpWidget(MaterialApp(
      theme: buildPairzeeTheme(Brightness.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: Scaffold(body: SingleChildScrollView(child: MoodCard(appState: app))),
    ));
    await tester.tap(find.byKey(const ValueKey('mood-happy')));
    await tester.pump();
    expect(app.moodSaving, isTrue);
    expect(app.user?.mood, 'happy');
    expect(find.textContaining('Saving your mood'), findsNothing);
    save.completeError(StateError('offline'));
    await tester.pump();
    expect(app.user?.mood, isNull);
    expect(find.textContaining('Try again'), findsOneWidget);
  });

}
