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
    ]) {
      testWidgets('Three tab screens $name ${brightness.name}', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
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
              if (largeText) 'mood': 'calm',
            },
          }, 'ari');
        final boundary = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildPairzeeTheme(brightness),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  padding: const EdgeInsets.only(top: 24, bottom: 24),
                  viewPadding: const EdgeInsets.only(top: 24, bottom: 24),
                  textScaler: TextScaler.linear(largeText ? 1.45 : 1),
                ),
                child: child!,
              ),
              // Actual Pair Space widgets with the production shell's 72dp
              // header and SafeArea treatment. No platform call/media fixtures.
              home: ListenableBuilder(
                listenable: app,
                builder: (context, _) => Scaffold(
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
                  appBar: PreferredSize(
                    preferredSize: const Size.fromHeight(72),
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(18, 6, 14, 6),
                        child: Row(
                          children: [
                            if (app.activeTab == 2)
                              IconButton(onPressed: () => app.setTab(1),
                                icon: const Icon(Icons.arrow_back_rounded)),
                            const Expanded(
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: AlignmentDirectional.centerStart,
                                  child: PairzeeLogo(height: 34, wordGap: 5),
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: () {},
                              icon: const Icon(
                                Icons.notifications_outlined,
                                size: 25,
                              ),
                            ),
                            const SizedBox(width: 2),
                            const AvatarBadge(name: 'Ari', size: 40),
                          ],
                        ),
                      ),
                    ),
                  ),
                  body: SafeArea(
                    top: false,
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
                ),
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
                '$target/${brightness.name}-three-tabs-$title.png',
              ).writeAsBytes(png!.buffer.asUint8List());
            } finally {
              frame.dispose();
            }
          });
        }

        expect(find.text('Bored? Pick a mood'), findsNothing);
        await capture('home');
        await tester.tap(find.byKey(const ValueKey('bottom-nav-1')));
        await tester.pumpAndSettle();
        expect(app.pairHangoutOpen, isTrue);
        expect(find.text('Bored? Pick a mood'), findsOneWidget);
        await settleCinematicArt(tester, {'assets/art/mood-picks.webp', 'assets/art/pair-cinematic-scene.webp', 'assets/art/pair-cinematic-tictactoe.webp', 'assets/art/pair-cinematic-chess.webp', 'assets/art/game-connect4.webp', 'assets/art/game-reversi.webp'});
        await tester.pumpAndSettle();
        await capture('hangout');
        await tester.tap(find.byKey(const ValueKey('bottom-nav-2')));
        // The mood orb has an intentionally continuous animation.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        expect(find.text('Profile settings'), findsOneWidget);
        await capture('settings');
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
