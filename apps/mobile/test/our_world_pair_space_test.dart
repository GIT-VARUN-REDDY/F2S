import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/growth.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/core/your_turn_round.dart';
import 'package:pairzee/features/pair/pair_space_screen.dart';
import 'package:pairzee/features/pair/watch_tab.dart';
import 'package:pairzee/features/pair/your_turn/your_turn_card.dart';
import 'package:pairzee/theme/pairzee_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/cinematic_capture_support.dart';

const _pairId = 'pair-preview';
const _day = '2026-12-20';
const _prompt = 'Draw a house.';

class _PreviewSocket extends CaptureRoomSocket {
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #timeout) return this;
    if (invocation.memberName == #emitWithAckAsync) {
      return Future<dynamic>.value({'ok': true, 'data': {'updatedAt': 0}});
    }
    return super.noSuchMethod(invocation);
  }

  @override
  void emitWithAck(String event, dynamic data,
      {Function? ack, bool binary = false}) {
    if (event == 'board:sync') {
      ack?.call({'ok': true, 'data': <Map<String, dynamic>>[]});
      return;
    }
    super.emitWithAck(event, data, ack: ack, binary: binary);
  }
}

class _TwoPeople {
  final drawings = <String, YourTurnDrawing>{};

  static String partner(String id) => id == 'ari' ? 'nila' : 'ari';

  YourTurnRound round(String id) {
    final mine = drawings[id];
    final theirs = drawings[partner(id)];
    final completed = mine != null && theirs != null;
    return YourTurnRound(
      pairId: _pairId,
      day: _day,
      prompt: _prompt,
      submitted: mine != null,
      partnerSubmitted: theirs != null,
      streak: YourTurnStreak(
        currentDays: completed ? 1 : 0,
        bestDays: completed ? 1 : 0,
        completedToday: completed,
      ),
      ownDrawing: mine,
      partnerDrawing: mine == null ? null : theirs,
    );
  }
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

  for (final brightness in Brightness.values) {
    testWidgets(
      'Pair Space drawing reveal and mood route in ${brightness.name}',
      (tester) async {
        tester.view.physicalSize = const Size(320, 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        SharedPreferences.setMockInitialValues({});
        final fixture = _TwoPeople();
        final boundary = GlobalKey();
        final states = <AppState>[];

        Future<void> mount(String id, {bool enabled = true}) async {
          final peer = _TwoPeople.partner(id);
          final state = AppState()
            ..socket = _PreviewSocket()
            ..socketConnected = true
            ..activeTab = 1
            ..user = UserMe.fromJson({
              'id': id,
              'pairId': _pairId,
              'name': id == 'ari' ? 'Ari' : 'Nila',
              'mood': 'calm',
              'onboarded': true,
            })
            ..pair = PairDto.fromJson({
              'id': _pairId,
              'partner': {
                'id': peer,
                'name': peer == 'ari' ? 'Ari' : 'Nila',
                'mood': 'calm',
              },
            }, id);
          states.add(state);
          await tester.pumpWidget(
            RepaintBoundary(
              key: boundary,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                key: ValueKey((id, enabled)),
                theme: buildPairzeeTheme(brightness),
                builder: (_, child) => PairzeeWatchLayer(child: child!),
                home: Scaffold(
                  body: WatchNavigationHost(
                    appState: state,
                    page: ListenableBuilder(
                    listenable: state,
                    builder: (context, child) => PairSpaceScreen(
                      appState: state,
                      onStartCall: (_) =>
                          fail('A Vibe suggestion must not dial by itself'),
                      ourWorldEnabled: enabled,
                      watchDocked: true,
                      loadGrowth: () async =>
                          const GrowthStatus(enabled: false),
                      yourTurnBuilder: (context, app) => YourTurnCard(
                        appState: app,
                        load: (pairId) async {
                          expect(pairId, _pairId);
                          return fixture.round(id);
                        },
                        submit: (pairId, day, drawing) async {
                          expect((pairId, day), (_pairId, _day));
                          expect(drawing.strokes, isNotEmpty);
                          fixture.drawings.putIfAbsent(id, () => drawing);
                          return fixture.round(id);
                        },
                      ),
                    ),
                  ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        Future<void> capture(String title) async {
          expect(tester.takeException(), isNull);
          final target = Platform.environment['PAIRZEE_OUR_WORLD_SHOTS'];
          if (target == null) return;
          await tester.runAsync(() async {
            final repaint =
                boundary.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final frame = await repaint.toImage(pixelRatio: 2);
            try {
              final png = await frame.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await Directory(target).create(recursive: true);
              await File(
                '$target/${brightness.name}-$title.png',
              ).writeAsBytes(png!.buffer.asUint8List());
            } finally {
              frame.dispose();
            }
          });
        }

        Future<void> act({required bool rightHalf}) async {
          final draw = find.text('Draw my half');
          await tester.ensureVisible(draw);
          await tester.tap(draw);
          await tester.pumpAndSettle();
          final canvas = find.byKey(const ValueKey('your-turn-canvas'));
          expect(
            find.text(
              rightHalf
                  ? 'You’re drawing the right half.'
                  : 'You’re drawing the left half.',
            ),
            findsOneWidget,
          );
          await tester.ensureVisible(canvas);
          final rect = tester.getRect(canvas);
          Offset point(double x, double y) =>
              rect.topLeft +
              Offset(rect.width * (rightHalf ? 1 - x : x), rect.height * y);
          final gesture = await tester.startGesture(point(.985, .76));
          for (final (x, y) in [(.32, .76), (.32, .46), (.985, .24)]) {
            await gesture.moveTo(point(x, y));
          }
          await gesture.up();
          await tester.pump();
          final send = find.text('Send my half');
          await tester.ensureVisible(send);
          await tester.tap(send);
          await tester.pumpAndSettle();
        }

        await mount('ari', enabled: false);
        expect(find.text('Today’s Task'), findsNothing);
        expect(find.text('Mood Picks'), findsNothing);

        await mount('ari');
        expect(find.text('Our World'), findsOneWidget);
        expect(find.text(_prompt), findsOneWidget);
        expect(tester.getTopLeft(find.text('Our World')).dy,
            lessThan(tester.getTopLeft(find.text('Today’s Task')).dy));
        expect(tester.getTopLeft(find.text('Today’s Task')).dy,
            lessThan(tester.getTopLeft(find.text('Mood Picks')).dy));
        expect(
          find.text('Draw the left half.'),
          findsOneWidget,
        );
        expect(
          find.text('The full picture appears when you both finish.'),
          findsOneWidget,
        );
        expect(find.text('Mood Picks'), findsOneWidget);
        expect(find.text('Your shared stats'), findsNothing);
        expect(tester.getSize(find.ancestor(of: find.text('Hangout'),
          matching: find.byType(Material)).first).width,
          closeTo(tester.getSize(find.ancestor(of: find.text('Mood Picks'),
          matching: find.byType(Material)).first).width, .01));
        await settleCinematicArt(tester, {
          'assets/art/our-world-home.webp',
          'assets/art/pair-cinematic-scene.webp',
          'assets/art/mood-picks.webp',
        });
        await tester.pumpAndSettle();
        expect(find.text('0-day streak'), findsOneWidget);
        expect(find.text('Finish together to start a streak.'), findsOneWidget);
        await capture('pair-space');
        final partnerAvatar = find.byKey(const ValueKey('world-partner-avatar'));
        expect(tester.widget<AvatarBadge>(partnerAvatar).showPresence, isFalse);
        final state = states.last;
        state.pair = state.pair!.copyWith(
          partner: state.pair!.partner.copyWith(isOnline: true));
        state.returnToPairHome();
        await tester.pumpAndSettle();
        expect(tester.widget<AvatarBadge>(partnerAvatar).showPresence, isTrue);
        expect(find.textContaining('Online now'), findsOneWidget);
        await capture('partner-online');
        state.pair = state.pair!.copyWith(
          partner: state.pair!.partner.copyWith(isOnline: false));
        state.returnToPairHome();
        await tester.pumpAndSettle();
        expect(tester.widget<AvatarBadge>(partnerAvatar).showPresence, isFalse);
        expect(find.textContaining('Offline'), findsOneWidget);
        final spark = find.byKey(const ValueKey('spark-send-❤️'));
        await tester.ensureVisible(spark);
        // The additional streak row makes the spark strip scroll just below
        // the initial viewport. Complete the scroll layout before holding it.
        await tester.pumpAndSettle();
        expect(spark.hitTestable(), findsOneWidget);
        final held = await tester.startGesture(tester.getCenter(spark));
        await tester.pump(const Duration(milliseconds: 600));
        await held.moveBy(const Offset(110, -185));
        await tester.pump(const Duration(milliseconds: 180));
        expect(find.byKey(const ValueKey('spark-follow-finger')), findsOneWidget);
        await capture('spark-hold');
        await held.up();
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('spark-follow-finger')), findsNothing);

        // Entertainment is a single entry on the home, not a visible grid.
        expect(find.text('Hangout'), findsOneWidget);
        expect(find.text('Games'), findsNothing);
        expect(find.text('Draw'), findsNothing);
        expect(find.text('Watch'), findsNothing);
        expect(find.text('Play Together'), findsNothing);
        await tester.ensureVisible(find.text('Hangout'));
        await tester.tap(find.text('Hangout'));
        await tester.pumpAndSettle();
        expect(states.last.pairHangoutOpen, isTrue);
        expect(states.last.pairSubTab, 0);
        expect(find.text('Our World'), findsNothing);
        expect(find.text('Today’s Task'), findsNothing);
        expect(find.text('Games'), findsOneWidget);
        expect(find.text('Draw'), findsOneWidget);
        expect(find.text('Watch'), findsOneWidget);
        expect(find.text('Play Together'), findsOneWidget);
        await settleCinematicArt(tester, {
          'assets/art/pair-cinematic-scene.webp',
        });
        await tester.pumpAndSettle();
        await capture('hangout');
        await tester.ensureVisible(find.text('Draw'));
        await tester.tap(find.text('Draw'));
        await tester.pumpAndSettle();
        expect(states.last.pairSubTab, 2);
        expect(find.text('Our World'), findsNothing);
        expect(find.text('Draw Together'), findsOneWidget);
        await settleCinematicArt(tester, {
          'assets/art/pair-cinematic-draw.webp',
        });
        await capture('hangout-draw');
        // Android Back from Hangout returns home without ending the pair.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(states.last.pairHangoutOpen, isFalse);
        expect(find.text('Our World'), findsOneWidget);
        expect(find.text('Games'), findsNothing);
        await act(rightHalf: false);
        expect(find.text('Check again'), findsOneWidget);
        expect(find.text('Their half'), findsNothing);
        expect(fixture.round('nila').partnerDrawing, isNull);
        expect(find.text('0-day streak'), findsOneWidget);
        expect(find.text('Today’s streak counted!'), findsNothing);

        await mount('nila');
        expect(
          find.text('Draw the right half.'),
          findsOneWidget,
        );
        expect(find.text('Their half'), findsNothing);
        await act(rightHalf: true);
        expect(fixture.drawings.keys, containsAll(['ari', 'nila']));
        expect(fixture.round('nila').canReveal, isTrue);
        expect(find.text('1-day streak'), findsOneWidget);
        expect(find.text('Today’s streak counted!'), findsOneWidget);
        expect(find.text('Both halves are ready'), findsOneWidget);
        expect(find.byKey(const ValueKey('your-turn-combined-reveal')), findsOneWidget);
        expect(find.text('Their half'), findsNothing);
        expect(find.text('Your half'), findsNothing);
        await Scrollable.ensureVisible(
          tester.element(find.text('Today’s Task')),
          alignment: .12,
        );
        await tester.pumpAndSettle();
        await capture('both-halves');

        await tester.ensureVisible(find.text('Mood Picks'));
        await tester.tap(find.text('Mood Picks'));
        await tester.pumpAndSettle();
        expect(
          find.text('An idea based on both current moods.'),
          findsOneWidget,
        );
        expect(find.text('Open Watch'), findsOneWidget);
        await capture('vibe-together');
        await tester.tap(find.text('Open Watch'));
        await tester.pumpAndSettle();
        expect(states.last.pairSubTab, 3);
        expect(states.last.pairHangoutOpen, isTrue);
        expect(find.text('Find on YouTube'), findsOneWidget);
        await settleCinematicArt(tester, {
          'assets/art/pair-cinematic-watch.webp',
        });
        await tester.pumpAndSettle();
        await capture('hangout-watch');
        // Drawing and Watch stay uncluttered; the home can be reached directly.
        await tester.scrollUntilVisible(find.byTooltip('Back to Our World'), -300,
            scrollable: find.byType(Scrollable).first);
        await tester.tap(find.byTooltip('Back to Our World'));
        await tester.pumpAndSettle();
        expect(states.last.pairSubTab, 0);
        expect(states.last.pairHangoutOpen, isFalse);
        expect(find.text('Our World'), findsOneWidget);
        expect(find.text('Both halves are ready'), findsOneWidget);
        // A game notification must still open Hangout directly.
        states.last.booted = true;
        states.last.handleNotificationRoute('/pair/games', {
          'type': 'game_invite',
          'inviteId': 'fixture-invite',
          'pairId': _pairId,
        });
        await tester.pumpAndSettle();
        expect(states.last.pairHangoutOpen, isTrue);
        expect(states.last.focusedGameInviteId, 'fixture-invite');
        expect(find.text('Games'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        for (final state in states) {
          state.dispose();
        }
      },
    );
  }
}
