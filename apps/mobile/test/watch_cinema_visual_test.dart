import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/pair/watch_tab.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

class _VisualWatchRoom extends AppState {
  final states = StreamController<Map<String, dynamic>>.broadcast();

  @override
  Stream<Map<String, dynamic>> get onWatchState => states.stream;

  @override
  void dispose() {
    unawaited(states.close());
    super.dispose();
  }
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
    testWidgets('Watch cinema, source and sync fit at 320dp (${brightness.name})',
        (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final app = _VisualWatchRoom()
        ..user = UserMe.fromJson({'id': 'self', 'pairId': 'room'})
        ..pair = PairDto.fromJson({
          'id': 'room',
          'partner': <String, dynamic>{'id': 'partner', 'name': 'Nila'},
        }, 'self');
      addTearDown(app.dispose);
      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildPairzeeTheme(brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: true,
                textScaler: TextScaler.linear(1.35),
              ),
              child: child!,
            ),
            home: Scaffold(
              body: WatchTab(
                appState: app,
                dockPairId: 'room',
                sharedLinkDraft: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
                playerPlaceholderBuilder: (context, video) => const ColoredBox(
                  color: Color(0xFF241C36),
                  child: Center(
                    child: Icon(Icons.slow_motion_video_rounded,
                        color: Color(0xFFEBD1FF), size: 64),
                  ),
                ),
                page: const SingleChildScrollView(
                  padding: EdgeInsets.all(12),
                  child: WatchControlsSlot(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Connecting to your pair'), findsOneWidget);
      expect(find.text('Find on YouTube'), findsOneWidget);
      expect(find.text('Load for both'), findsOneWidget);
      expect(find.text('https://www.youtube.com/watch?v=dQw4w9WgXcQ'), findsOneWidget);
      Future<void> capture(String state) async {
        expect(tester.takeException(), isNull, reason: state);
        final output = Platform.environment['PAIRZEE_WATCH_SCREENSHOTS'];
        if (output == null) return;
        await tester.runAsync(() async {
          final boundary = boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 2);
          try {
            final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
            await Directory(output).create(recursive: true);
            await File('$output/${brightness.name}-$state.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }

      await capture('watch-ready-to-share');
      app.socketConnected = true;
      // Notify via a public setter; the connection is synthetic for this fixture.
      app.setPairSubTab(3);
      app.states.add({'updatedAt': 1, 'videoId': 'dQw4w9WgXcQ', 'playing': false});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Room connected'), findsOneWidget);
      expect(find.text('Paused for both'), findsOneWidget);
      expect(find.byTooltip('Full screen'), findsOneWidget);
      await capture('watch-paused-fixture');

      await tester.tap(find.byTooltip('Full screen'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Exit full screen'), findsOneWidget);
      expect(find.text('Watch Together'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Full screen'), findsOneWidget);
      expect(find.text('Paused for both'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
