import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/growth.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/pair/pair_space_screen.dart';
import 'package:pairzee/features/pair/pair_pill_preferences.dart';
import 'package:pairzee/theme/pairzee_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _PairFixture extends AppState {
  @override
  Future<void> connectSocket() async {}
}

void main() {
  setUpAll(() async {
    final artifacts = File(Platform.resolvedExecutable).parent.parent.parent;
    final fonts = Platform.environment['PAIRZEE_SCREENSHOT_FONT_DIR'] ??
        '${artifacts.path}/material_fonts';
    if (!File('$fonts/Roboto-Regular.ttf').existsSync()) return;
    final roboto = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium', 'Bold', 'Black']) {
      roboto.addFont(File('$fonts/Roboto-$weight.ttf')
          .readAsBytes()
          .then(ByteData.sublistView));
    }
    await roboto.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(File('$fonts/MaterialIcons-Regular.otf')
          .readAsBytes()
          .then(ByteData.sublistView));
    await icons.load();
  });

  for (final brightness in Brightness.values) {
    testWidgets('Pair Space canvas fits and keeps calls available, ${brightness.name}',
        (tester) async {
      final variant = Platform.environment['PAIRZEE_CANVAS_VARIANT'] ?? 'after';
      final size = variant == 'large-text' ? const Size(320, 640) : const Size(390, 780);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final app = _PairFixture()
        ..user = UserMe.fromJson({
          'id': 'fixture-a', 'name': 'Aria', 'pairId': 'pair-1',
          'onboarded': true,
        })
        ..pair = PairDto.fromJson({
          'id': 'pair-1',
          'createdAt': DateTime.now().subtract(const Duration(days: 4)).toIso8601String(),
          'partner': {'id': 'fixture-b', 'name': 'Nila', 'online': true},
          'stats': {'games': 3},
        }, 'fixture-a')
        ..unreadChat = 2;
      addTearDown(app.dispose);
      final key = GlobalKey();
      final calls = <String>[];
      await tester.pumpWidget(RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildPairzeeTheme(brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: TextScaler.linear(variant == 'large-text' ? 1.55 : 1.0),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: ListenableBuilder(
              listenable: app,
              builder: (_, child) => PairSpaceScreen(
                appState: app,
                onStartCall: calls.add,
                watchDocked: true,
                loadGrowth: () async => const GrowthStatus(enabled: false),
              ),
            ),
          ),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(tester.takeException(), isNull);
      if (variant != 'before') {
        final title = find.byKey(const ValueKey('pair-cinematic-title'));
        final artwork = find.byKey(const ValueKey('pair-cinematic-art'));
        final pairMenu = find.byTooltip('Pair safety and options');
        expect(title, findsOneWidget);
        expect(artwork, findsOneWidget);
        expect(pairMenu, findsOneWidget);
        expect(tester.getBottomLeft(title).dy, lessThan(tester.getTopLeft(artwork).dy));
        expect(tester.getSize(artwork).aspectRatio, closeTo(1.73, .02));
        expect(tester.getBottomLeft(artwork).dy,
            lessThan(tester.getTopLeft(find.text('Games')).dy));
        Finder heroAsset(String name) => find.descendant(
          of: artwork,
          matching: find.byKey(ValueKey('assets/art/pair-cinematic-$name.webp')),
        );
        expect(heroAsset('scene'), findsOneWidget);
        for (final (tab, name) in [('Draw', 'draw'), ('Watch', 'watch'), ('Games', 'scene')]) {
          final label = find.text(tab);
          await tester.ensureVisible(label);
          await tester.tap(label);
          await tester.pump();
          final scroller = find.descendant(
            of: find.byType(PairSpaceScreen),
            matching: find.byType(Scrollable),
          ).first;
          tester.state<ScrollableState>(scroller).position.jumpTo(0);
          await tester.pump(const Duration(milliseconds: 300));
          expect(heroAsset(name), findsOneWidget);
          expect(tester.getSize(artwork).aspectRatio,
              closeTo(name == 'scene' ? 1.73 : 2.10, .02));
          for (final other in ['scene', 'draw', 'watch'].where((x) => x != name)) {
            expect(heroAsset(other), findsNothing);
          }
        }

        await tester.tap(pairMenu);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('Report Nila'), findsOneWidget);
        expect(find.text('Block Nila'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('Aria & Nila'), findsOneWidget);
        expect(find.byType(ChatUnreadDot), findsOneWidget);
        expect(find.text('Games'), findsOneWidget);
        final actionWidth = tester.getSize(find.byKey(const ValueKey(PairPill.voice))).width;
        expect(tester.getSize(find.byKey(const ValueKey(PairPill.video))).width,
            closeTo(actionWidth, 1));
        expect(tester.getSize(find.byKey(const ValueKey(PairPill.chat))).width,
            closeTo(actionWidth, 1));
        await tester.tap(find.text('Voice call'));
        await tester.tap(find.text('Video call'));
        expect(calls, ['audio', 'video']);
      }

      final out = Platform.environment['PAIRZEE_CANVAS_OUTPUT'];
      if (out != null) {
        await tester.runAsync(() async {
          final boundary = key.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 2);
          try {
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            await Directory(out).create(recursive: true);
            await File('$out/$variant-${brightness.name}.png')
                .writeAsBytes(png!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
