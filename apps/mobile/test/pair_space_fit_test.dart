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
      ('360x785', const Size(360, 785), false),
      ('320x640', const Size(320, 640), true),
    ]) {
      testWidgets('Pair Space fit $name ${brightness.name}', (tester) async {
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
              home: Scaffold(
                appBar: PreferredSize(
                  preferredSize: const Size.fromHeight(72),
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 6, 14, 6),
                      child: Row(
                        children: [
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
                  child: SizedBox.expand(
                    key: const ValueKey('fit-body'),
                    child: PairSpaceScreen(
                      appState: app,
                      ourWorldEnabled: true,
                      watchDocked: true,
                      onStartCall: (_) => fail('Preview must not make calls'),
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
        );
        await tester.pumpAndSettle();
        expect(find.text('Our World'), findsOneWidget);
        expect(find.text('Today’s Task'), findsOneWidget);
        expect(find.text('2-day streak'), findsOneWidget);
        await settleCinematicArt(tester, {
          'assets/art/our-world-home.webp',
          'assets/art/pair-cinematic-scene.webp',
          'assets/art/mood-picks.webp',
        });
        await tester.pumpAndSettle();
        final pill = find.byKey(const ValueKey('spark-glass-pill'));
        final heading = find.text('Send a spark');
        final edit = find.text('Edit');
        final horizontal = find.byKey(const ValueKey('spark-row-scroll'));
        expect(pill, findsOneWidget);
        for (final child in [heading, edit, horizontal]) {
          expect(find.descendant(of: pill, matching: child), findsOneWidget);
        }

        final body = tester.getRect(find.byKey(const ValueKey('fit-body')));
        final mainScroll = find
            .descendant(
              of: find.byType(ListView).first,
              matching: find.byType(Scrollable),
            )
            .first;
        final mainPosition = tester.state<ScrollableState>(mainScroll).position;
        if (name == '390x844') {
          // The ordinary idle screen should not need a scroll on a tall phone.
          expect(mainPosition.maxScrollExtent, lessThanOrEqualTo(2));
        }
        if (largeText) {
          expect(mainPosition.maxScrollExtent, greaterThan(0));
        }
        // A small phone can reach the same footer through the normal scroll.
        mainPosition.jumpTo(mainPosition.maxScrollExtent);
        await tester.pumpAndSettle();
        final cardRect = tester.getRect(pill);
        expect(cardRect.bottom, closeTo(body.bottom - 12, 2));
        expect(cardRect.left, closeTo(body.left + 16, .5));
        expect(cardRect.right, closeTo(body.right - 16, .5));
        final buttons = [
          for (final emoji in [...kEmojiBursts, _custom])
            find.byKey(ValueKey('spark-send-$emoji')),
        ];
        for (final button in buttons) {
          expect(button, findsOneWidget);
          expect(tester.getSize(button).width, greaterThanOrEqualTo(44));
          expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
        }
        final centers = buttons.map(tester.getCenter).toList();
        final step = centers[1].dx - centers[0].dx;
        for (var i = 2; i < centers.length; i++) {
          expect(centers[i].dx - centers[i - 1].dx, closeTo(step, .1));
        }
        final horizontalScrollable = find
            .descendant(of: horizontal, matching: find.byType(Scrollable))
            .first;
        final horizontalPosition = tester
            .state<ScrollableState>(horizontalScrollable)
            .position;
        if (!largeText) {
          expect(horizontalPosition.maxScrollExtent, lessThanOrEqualTo(.5));
          final rowRect = tester.getRect(horizontal);
          expect(centers.first.dx - rowRect.left, closeTo(step / 2, .5));
          expect(rowRect.right - centers.last.dx, closeTo(step / 2, .5));
        } else {
          // On a narrow display, retain 44×48 targets instead of squashing
          // the seventh shortcut; the same pill scrolls horizontally.
          expect(horizontalPosition.maxScrollExtent, greaterThan(0));
        }

        final target = Platform.environment['PAIRZEE_OUR_WORLD_SHOTS'];
        if (target != null) {
          await tester.runAsync(() async {
            final repaint =
                boundary.currentContext!.findRenderObject()
                    as RenderRepaintBoundary;
            final frame = await repaint.toImage(pixelRatio: 2);
            try {
              final png = await frame.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await Directory(target).create(recursive: true);
              await File(
                '$target/${brightness.name}-fit-home-$name.png',
              ).writeAsBytes(png!.buffer.asUint8List());
            } finally {
              frame.dispose();
            }
          });
        }

        if (largeText) {
          horizontalPosition.jumpTo(horizontalPosition.maxScrollExtent);
          await tester.pumpAndSettle();
        }
        await tester.tap(buttons.last);
        await tester.pump();
        expect(socket.sent, [_custom]);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        app.dispose();
      });
    }
  }
}
