import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/api_client.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/free_together.dart';
import 'package:pairzee/core/growth.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/core/push_intent.dart';
import 'package:pairzee/core/your_turn_round.dart';
import 'package:pairzee/features/pair/free_together/free_together_card.dart';
import 'package:pairzee/features/pair/pair_space_screen.dart';
import 'package:pairzee/features/pair/your_turn/your_turn_card.dart';
import 'package:pairzee/theme/pairzee_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/cinematic_capture_support.dart';

const _pair = 'pair-preview';
final _origin = DateTime.utc(2026, 12, 23, 9);
final _uuid = RegExp(
  r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
);

class _Fixture {
  Duration elapsed = Duration.zero;
  final until = <String, DateTime>{};
  DateTime get now => _origin.add(elapsed);

  FreeTogetherStatus status(String id) {
    final own = until[id];
    final other = until[id == 'ari' ? 'nila' : 'ari'];
    final free = own != null && own.isAfter(now) ? own : null;
    final partner = other != null && other.isAfter(now) ? other : null;
    final overlap = free == null || partner == null
        ? null
        : free.isBefore(partner)
        ? free
        : partner;
    return FreeTogetherStatus.fromJson({
      'pairId': _pair,
      'serverNow': now.toIso8601String(),
      'myUntil': free?.toIso8601String(),
      'overlapUntil': overlap?.toIso8601String(),
      'matchId': overlap == null ? null : 'preview-window',
    });
  }

  FreeTogetherStatus update(String id, int? minutes) {
    if (minutes == null) {
      until.remove(id);
    } else {
      expect([5, 15, 30], contains(minutes));
      until[id] = now.add(Duration(minutes: minutes));
    }
    return status(id);
  }
}

AppState _person(String id) {
  final peer = id == 'ari' ? 'nila' : 'ari';
  return AppState()
    ..booted = true
    ..socket = CaptureRoomSocket()
    ..socketConnected = true
    ..activeTab = 1
    ..user = UserMe.fromJson({
      'id': id,
      'pairId': _pair,
      'name': id == 'ari' ? 'Ari' : 'Nila',
      'onboarded': true,
    })
    ..pair = PairDto.fromJson({
      'id': _pair,
      'partner': {'id': peer, 'name': peer == 'ari' ? 'Ari' : 'Nila'},
    }, id);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await loadCaptureEmoji();
    final fonts = Platform.environment['PAIRZEE_SCREENSHOT_FONT_DIR'];
    if (fonts == null) return;
    final roboto = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium', 'Bold', 'Black']) {
      roboto.addFont(
        File(
          '$fonts/Roboto-$weight.ttf',
        ).readAsBytes().then(ByteData.sublistView),
      );
    }
    await roboto.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(
        File(
          '$fonts/MaterialIcons-Regular.otf',
        ).readAsBytes().then(ByteData.sublistView),
      );
    await icons.load();
  });

  test('server window validates bounds and consistent match data', () {
    final f = _Fixture();
    expect(f.status('ari').myWindow, Duration.zero);
    f.update('ari', 30);
    expect(f.status('ari').matchId, isNull);
    f.update('nila', 5);
    expect(f.status('ari').myWindow, const Duration(minutes: 30));
    expect(f.status('ari').sharedWindow, const Duration(minutes: 5));
    expect(f.status('nila').sharedWindow, const Duration(minutes: 5));
    expect(
      () => FreeTogetherStatus.fromJson({
        'pairId': _pair,
        'serverNow': _origin.toIso8601String(),
        'myUntil': null,
        'overlapUntil': _origin
            .add(const Duration(minutes: 5))
            .toIso8601String(),
        'matchId': 'impossible',
      }),
      throwsFormatException,
    );
    final ids = List.generate(8, (_) => freeTogetherRequestId());
    expect(ids.every(_uuid.hasMatch), isTrue);
    expect(ids.toSet().length, ids.length);
  });

  test('invite push and inbox only navigate to a verified current pair', () {
    final app = _person('ari')
      ..activeTab = 0
      ..pairHangoutOpen = true
      ..pairSubTab = 3;
    addTearDown(app.dispose);
    final expiry = DateTime.now().add(const Duration(minutes: 2));
    final payload = {
      'type': 'free_together',
      'recipientId': 'ari',
      'pairId': _pair,
      'matchId': 'match-a',
      'expiresAt': expiry.toIso8601String(),
    };
    expect(
      PushIntent.parse('/pair', payload)?.destination,
      PushDestination.freeTogether,
    );
    expect(
      PushIntent.parse('/pair', {
        ...payload,
        'expiresAt': expiry.millisecondsSinceEpoch.toString(),
      })?.destination,
      PushDestination.freeTogether,
    );
    expect(PushIntent.parse('/pair', {...payload, 'matchId': null}), isNull);
    app.handleNotificationRoute('/pair', {...payload, 'pairId': 'old'});
    app.handleNotificationRoute('/pair', {...payload, 'recipientId': 'other'});
    app.handleNotificationRoute('/pair', {...payload, 'expiresAt': '1000'});
    expect(app.activeTab, 0);
    expect(app.freeTogetherFocusRevision, 0);
    app.handleNotificationRoute('/pair', payload);
    expect(app.activeTab, 1);
    expect(app.pairHangoutOpen, isFalse);
    expect(app.pairSubTab, 0);
    expect(app.freeTogetherFocusRevision, 1);
    expect(app.pushChatRequested, isFalse);
    final revision = app.freeTogetherRevision;
    app.receiveFreeTogetherHint({'pairId': 'previous-pair'});
    expect(app.freeTogetherRevision, revision);
    app.receiveFreeTogetherHint({'pairId': _pair});
    expect(app.freeTogetherRevision, revision + 1);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'Free Together real Pair Space opt-in, mutual match and expiry in ${brightness.name}',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        SharedPreferences.setMockInitialValues({});
        final f = _Fixture();
        final states = <AppState>[];
        final boundary = GlobalKey();
        Future<void> mount(String id) async {
          final state = _person(id);
          states.add(state);
          await tester.pumpWidget(
            RepaintBoundary(
              key: boundary,
              child: MaterialApp(
                key: ValueKey(id),
                debugShowCheckedModeBanner: false,
                theme: buildPairzeeTheme(brightness),
                home: Scaffold(
                  body: ListenableBuilder(
                    listenable: state,
                    builder: (_, child) => PairSpaceScreen(
                      appState: state,
                      onStartCall: (_) =>
                          fail('Availability must not dial anyone'),
                      ourWorldEnabled: true,
                      freeTogetherEnabled: true,
                      freeTogetherBuilder: (_, app, open) => FreeTogetherCard(
                        appState: app,
                        onOpenHangout: open,
                        now: () => f.elapsed,
                        load: (pairId) async {
                          expect(pairId, _pair);
                          return f.status(id);
                        },
                        submit: (pairId, minutes, requestId) async {
                          expect(pairId, _pair);
                          expect(_uuid.hasMatch(requestId), isTrue);
                          return f.update(id, minutes);
                        },
                      ),
                      loadGrowth: () async =>
                          const GrowthStatus(enabled: false),
                      yourTurnBuilder: (_, app) => YourTurnCard(
                        appState: app,
                        load: (_) async => const YourTurnRound(
                          pairId: _pair,
                          day: '2026-12-23',
                          prompt: 'Draw a house.',
                          submitted: false,
                          partnerSubmitted: false,
                          ownDrawing: null,
                          partnerDrawing: null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await settleCinematicArt(tester, {
            'assets/art/our-world-home.webp',
            'assets/art/pair-cinematic-scene.webp',
            'assets/art/mood-picks.webp',
          });
          await tester.pumpAndSettle();
        }

        Future<void> capture(String state) async {
          expect(tester.takeException(), isNull);
          final path = Platform.environment['PAIRZEE_OUR_WORLD_SHOTS'];
          if (path == null) return;
          await tester.runAsync(() async {
            final repaint =
                boundary.currentContext!.findRenderObject()
                    as RenderRepaintBoundary;
            final frame = await repaint.toImage(pixelRatio: 2);
            try {
              final png = await frame.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await Directory(path).create(recursive: true);
              await File(
                '$path/${brightness.name}-free-together-$state.png',
              ).writeAsBytes(png!.buffer.asUint8List());
            } finally {
              frame.dispose();
            }
          });
        }

        Future<void> tap(String label) async {
          final finder = find.text(label);
          expect(finder, findsOneWidget);
          await tester.ensureVisible(finder);
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        await mount('ari');
        expect(find.text('Free Together'), findsOneWidget);
        expect(find.text('I’m free'), findsOneWidget);
        await capture('idle');
        await tap('I’m free');
        expect(find.text('5 min'), findsOneWidget);
        expect(find.text('15 min'), findsOneWidget);
        expect(find.text('30 min'), findsOneWidget);
        await tap('30 min');
        await capture('duration');
        await tap('Make time');
        expect(find.text('30:00'), findsOneWidget);
        expect(
          find.text('We’ll tell you when you’re both free.'),
          findsOneWidget,
        );
        expect(find.text('Hang out'), findsNothing);
        await capture('waiting');

        await mount('nila');
        // Being someone's pair does not reveal their private availability.
        expect(find.text('I’m free'), findsOneWidget);
        await tap('I’m free');
        await tap('5 min');
        await tap('Make time');
        expect(find.text('You both made time. 💜'), findsOneWidget);
        expect(find.text('5:00'), findsOneWidget);

        await mount('ari');
        expect(find.text('Hang out'), findsOneWidget);
        expect(find.text('5:00'), findsOneWidget);
        await capture('matched');

        // The match cannot survive a cancellation hint.
        f.update('nila', null);
        states.last.receiveFreeTogetherHint({'pairId': _pair});
        await tester.pumpAndSettle();
        expect(find.text('Hang out'), findsNothing);
        expect(find.text('30:00'), findsOneWidget);
        f.update('nila', 5);
        states.last.receiveFreeTogetherHint({'pairId': _pair});
        await tester.pumpAndSettle();
        expect(find.text('Hang out'), findsOneWidget);
        f.elapsed += const Duration(minutes: 5, seconds: 1);
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.text('Hang out'), findsNothing);
        await tap('End availability');
        expect(find.text('I’m free'), findsOneWidget);
        expect(f.status('ari').myWindow, Duration.zero);
        await capture('ended');
        await tester.pumpWidget(const SizedBox.shrink());
        for (final state in states) {
          state.dispose();
        }
      },
    );
  }

  testWidgets('legacy backend, offline retry and idempotent retry', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final app = _person('ari');
    final fixture = _Fixture();
    bool unavailable = true;
    bool failWrite = true;
    final attempted = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildPairzeeTheme(Brightness.light),
        home: Scaffold(
          body: FreeTogetherCard(
            appState: app,
            now: () => fixture.elapsed,
            onOpenHangout: () => fail('No verified match'),
            load: (_) async {
              if (unavailable) throw ApiError('Not found', statusCode: 404);
              return fixture.status('ari');
            },
            submit: (_, minutes, id) async {
              attempted.add(id);
              if (failWrite) throw ApiError('Offline');
              return fixture.update('ari', minutes);
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Not available just yet.'), findsOneWidget);
    expect(find.text('I’m free'), findsNothing);
    unavailable = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('I’m free'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make time'));
    await tester.pumpAndSettle();
    expect(find.text('Couldn’t confirm your availability.'), findsOneWidget);
    expect(find.text('Hang out'), findsNothing);
    failWrite = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(attempted.length, 2);
    expect(attempted[0], attempted[1]);
    expect(find.text('15:00'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    app.dispose();
  });

  testWidgets('a delayed previous account result cannot display a match', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final app = _person('ari');
    final fixture = _Fixture()
      ..update('ari', 15)
      ..update('nila', 15);
    final old = Completer<FreeTogetherStatus>();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildPairzeeTheme(Brightness.light),
        home: Scaffold(
          body: FreeTogetherCard(
            appState: app,
            now: () => fixture.elapsed,
            onOpenHangout: () => fail('Unexpected match'),
            load: (_) => old.future,
          ),
        ),
      ),
    );
    await tester.pump();
    app.user = UserMe.fromJson({'id': 'different', 'onboarded': true});
    app.pair = null;
    app.returnToPairHome();
    await tester.pump();
    old.complete(fixture.status('ari'));
    await tester.pumpAndSettle();
    expect(find.text('Free Together'), findsNothing);
    expect(find.text('Hang out'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    app.dispose();
  });
}
