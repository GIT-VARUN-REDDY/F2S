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
import 'package:pairzee/features/pair/pair_surface.dart';
import 'package:pairzee/theme/pairzee_templates.dart';
import 'package:pairzee/features/shell/pairzee_bottom_nav.dart';
import 'package:pairzee/features/profile/profile_screen.dart';
import 'package:pairzee/features/pair/your_turn/your_turn_card.dart';
import 'package:pairzee/theme/pairzee_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/cinematic_capture_support.dart';

const _pairId = 'fit-preview-pair';
const _custom = '🐼';

class _FitSocket extends CaptureRoomSocket {
  final sent = <String>[];

  @override
  void emit(String event, [dynamic data]) {
    if (event == 'emoji:send' && data is Map && data['emoji'] is String) {
      sent.add(data['emoji'] as String);
    }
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
    for (final (name, size, largeText) in [
      ('390x844', const Size(390, 844), false),
      ('430x950', const Size(430, 950), false),
      ('320x700', const Size(320, 700), true),
    ]) {
      testWidgets('Three tab screens $name ${brightness.name}', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        const security = MethodChannel('app.pairzee/security');
        messenger.setMockMethodCallHandler(security, (call) async =>
            call.method == 'getAppVersion' ? {'versionName': '1.0.24'} : null);
        addTearDown(() => messenger.setMockMethodCallHandler(security, null));
        SharedPreferences.setMockInitialValues({
          'pairzee.custom_sparks.ari': [_custom],
        });
        final socket = _FitSocket();
        final app = AppState()
          ..socket = socket
          ..socketConnected = true
          ..activeTab = 1
          ..user = UserMe.fromJson({
            'id': 'ari',
            'pairId': _pairId,
            'name': 'Ari',
            'onboarded': true,
          })
          ..pair = PairDto.fromJson({
            'id': _pairId,
            'partner': {
              'id': 'nila',
              'name': 'Nila',
              'isOnline': true,
              if (name != '390x844') 'mood': 'calm',
            },
          }, 'ari');
        final boundary = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildPairzeeTheme(brightness, appearance: name == '430x950'
                  ? (brightness == Brightness.light ? PairzeeTemplate.dusk.appearance.light : PairzeeTemplate.dusk.appearance.dark)
                  : (brightness == Brightness.light ? PairzeeTemplate.rose.appearance.light : PairzeeTemplate.rose.appearance.dark)),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  padding: const EdgeInsets.only(top: 24, bottom: 24),
                  viewPadding: const EdgeInsets.only(top: 24, bottom: 24),
                  textScaler: TextScaler.linear(largeText ? 1.45 : 1),
                ),
                child: child!,
              ),
              // Actual widgets with the continuous production backdrop and SafeArea.
              home: ListenableBuilder(
                listenable: app,
                builder: (context, _) => Stack(children: [
                  const Positioned.fill(child: PairSpaceGlassBackdrop()),
                  Scaffold(backgroundColor: Colors.transparent,
                  bottomNavigationBar: PairzeeBottomNav(
                    selected: app.activeTab == 2
                        ? 2
                        : app.pairHangoutOpen
                        ? 1
                        : 0,
                    onSelected: (i) {
                      if (i == 2) {
                        app.setTab(2);
                        return;
                      }
                      if (i == 0) app.returnToPairHome();
                      if (i == 1 && !app.pairHangoutOpen) app.setPairSubTab(0);
                      app.setTab(1);
                    },
                  ),
                  body: SafeArea(
                    top: true,
                    left: false,
                    right: false,
                    bottom: false,
                    child: SizedBox.expand(
                      key: const ValueKey('fit-body'),
                      child: app.activeTab == 2
                          ? ProfileScreen(appState: app)
                          : PairSpaceScreen(
                              appState: app,
                              ourWorldEnabled: true,
                              watchDocked: true,
                              bottomNavigation: true,
                              showHomeNotifications: !app.pairHangoutOpen,
                              shellBackdrop: true,
                              onStartCall: (_) =>
                                  fail('Preview must not make calls'),
                              loadGrowth: () async =>
                                  const GrowthStatus(enabled: false),
                              yourTurnBuilder: (_, state) => YourTurnCard(
                                appState: state,
                                load: (_) async => const YourTurnRound(
                                  pairId: _pairId,
                                  day: '2026-12-23',
                                  prompt: 'Draw a house.',
                                  submitted: false,
                                  partnerSubmitted: false,
                                  streak: YourTurnStreak(
                                    currentDays: 2,
                                    bestDays: 2,
                                    completedToday: false,
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                )]),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Our World'), findsOneWidget);
        expect(find.text('Today’s Task'), findsOneWidget);
        expect(find.text('2-day streak'), findsOneWidget);
        await settleCinematicArt(tester, {'assets/art/our-world-home.webp'});
        await tester.pumpAndSettle();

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
                '$target/${brightness.name}-$name-$title.png',
              ).writeAsBytes(png!.buffer.asUint8List());
            } finally {
              frame.dispose();
            }
          });
        }

        expect(find.text('Bored? Pick a mood'), findsNothing);
        expect(find.byKey(const ValueKey('home-floating-notifications')), findsOneWidget);
        if (name == '430x950') {
          final hero = tester.getRect(find.byKey(const ValueKey('home-hero-card')));
          final actions = tester.getRect(find.byKey(const ValueKey('home-action-row')));
          final task = tester.getRect(find.text('Today’s Task'));
          final spark = tester.getRect(find.byKey(const ValueKey('spark-glass-pill')));
          final body = tester.getRect(find.byKey(const ValueKey('fit-body')));
          expect(actions.top - hero.bottom, lessThan(30));
          expect(task.top - actions.bottom, lessThan(48));
          expect(spark.bottom, lessThanOrEqualTo(body.bottom + 1));
          expect(body.bottom - spark.bottom, lessThan(42));
        }
        final pill = tester.widget<DecoratedBox>(find.byKey(const ValueKey('bottom-nav-selection')));
        expect((pill.decoration as BoxDecoration).gradient, isA<LinearGradient>());
        expect(((pill.decoration as BoxDecoration).gradient! as LinearGradient).colors,
            PairzeeColors.of(tester.element(find.byKey(const ValueKey('bottom-nav-selection')))).activePillGrad.colors);
        expect(find.byKey(const ValueKey('shell-top-header')), findsNothing);
        await capture('home');
        await tester.tap(find.byKey(const ValueKey('bottom-nav-1')));
        await tester.pumpAndSettle();
        expect(app.pairHangoutOpen, isTrue);
        expect(find.text('Bored? Pick a mood'), findsOneWidget);
        await settleCinematicArt(tester, {'assets/art/mood-picks.webp', 'assets/art/pair-cinematic-scene.webp', 'assets/art/pair-cinematic-tictactoe.webp', 'assets/art/pair-cinematic-chess.webp', 'assets/art/game-connect4.webp', 'assets/art/game-reversi.webp'});
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('home-floating-notifications')), findsNothing);
        await capture('hangout');
        if (name == '390x844') {
          final primaryScroll = find.descendant(
              of: find.byType(ListView).first,
              matching: find.byType(Scrollable),
          ).first;
          await tester.scrollUntilVisible(
            find.byKey(const ValueKey('game-cover-battleship')),
            350,
            scrollable: primaryScroll,
          );
          await tester.pumpAndSettle();
          final position = tester.state<ScrollableState>(primaryScroll).position;
          position.jumpTo(position.maxScrollExtent);
          await tester.pumpAndSettle();
          await settleCinematicArt(tester, {
            'assets/art/game-checkers.webp', 'assets/art/game-dots.webp',
            'assets/art/game-mancala.webp', 'assets/art/game-battleship.webp',
          });
          await tester.pumpAndSettle();
          await capture('hangout-more');
          position.jumpTo(0);
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byKey(const ValueKey('bottom-nav-2')));
        // The mood orb has an intentionally continuous animation.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        expect(find.text('Edit profile'), findsOneWidget);
        final editButton = tester.getRect(find.byKey(const ValueKey('settings-edit-profile')));
        final body = tester.getRect(find.byKey(const ValueKey('fit-body')));
        if (!largeText) expect(body.right - editButton.right, lessThan(44));
        expect(find.text('All themes'), findsOneWidget);
        expect(find.text('Check for updates'), findsOneWidget);
        expect(find.byKey(const ValueKey('home-floating-notifications')), findsNothing);
        await capture('settings');
        await tester.ensureVisible(find.text('Notifications'));
        await tester.tap(find.text('Notifications'));
        await tester.pump();
        expect(find.text('Do Not Disturb'), findsOneWidget);
        expect(find.text('Push notifications'), findsOneWidget);
        await tester.tap(find.byTooltip('Back to Settings'));
        await tester.pump();
        await tester.ensureVisible(find.text('Privacy & safety'));
        await tester.tap(find.text('Privacy & safety'));
        await tester.pump();
        expect(find.text('Show me in Discover'), findsOneWidget);
        expect(find.text('Delete my account'), findsOneWidget);
        await tester.tap(find.byTooltip('Back to Settings'));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('bottom-nav-0')));
        await tester.pumpAndSettle();
        expect(find.text('Our World'), findsOneWidget);
        expect(find.text('Bored? Pick a mood'), findsNothing);
        await tester.pumpWidget(const SizedBox());
        app.dispose();
      });
    }
  }
}
