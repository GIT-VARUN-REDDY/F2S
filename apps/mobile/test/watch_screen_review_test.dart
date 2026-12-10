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

class _WatchFixture extends AppState {
  final watch = StreamController<Map<String, dynamic>>.broadcast();
  @override
  Stream<Map<String, dynamic>> get onWatchState => watch.stream;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final cache = File(Platform.resolvedExecutable).parent.parent.parent;
    final fonts = '${cache.path}/material_fonts';
    if (!File('$fonts/Roboto-Regular.ttf').existsSync()) return;
    final defaultFont = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium', 'Bold', 'Black']) {
      defaultFont.addFont(File('$fonts/Roboto-$weight.ttf')
          .readAsBytes()
          .then(ByteData.sublistView));
    }
    await defaultFont.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(File('$fonts/MaterialIcons-Regular.otf')
          .readAsBytes()
          .then(ByteData.sublistView));
    await icons.load();
  });

  testWidgets('Watch screen changes controls with the shared player state',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = _WatchFixture()
      ..pair = PairDto.fromJson({
        'id': 'local-pair',
        'partner': {'id': 'b', 'name': 'Nila'}
      }, 'a')
      ..socketConnected = true;
    final key = GlobalKey();
    final theme = buildPairzeeTheme(
        Platform.environment['PAIRZEE_WATCH_DARK'] == '1'
            ? Brightness.dark
            : Brightness.light);
    await tester.pumpWidget(RepaintBoundary(
      key: key,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme.copyWith(
          textTheme: theme.textTheme.apply(fontFamily: 'Roboto'),
          primaryTextTheme: theme.primaryTextTheme.apply(fontFamily: 'Roboto'),
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: theme.outlinedButtonTheme.style?.copyWith(
              textStyle: WidgetStatePropertyAll(
                theme.outlinedButtonTheme.style?.textStyle
                    ?.resolve({})?.copyWith(fontFamily: 'Roboto'),
              ),
            ),
          ),
        ),
        home: Scaffold(
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: WatchTab(
                appState: app,
                playerPlaceholderBuilder: (context, id) => const ColoredBox(
                  color: Color(0xFF211930),
                  child: Center(
                      child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.ondemand_video_outlined,
                          size: 37, color: Colors.white70),
                      SizedBox(height: 8),
                      Text('Video area (test fixture)',
                          style: TextStyle(color: Colors.white)),
                    ],
                  )),
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    Future<void> capture(String label) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull);
      final output = Platform.environment['PAIRZEE_CALL_SCREENSHOTS'];
      if (output == null) return;
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final frame = await boundary.toImage(pixelRatio: 2);
        try {
          final bytes = await frame.toByteData(format: ui.ImageByteFormat.png);
          await Directory(output).create(recursive: true);
          await File('$output/$label.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
        } finally {
          frame.dispose();
        }
      });
    }

    await capture('07-watch-entry');
    expect(find.text('Watch Together'), findsOneWidget);
    expect(find.text('Play for both'), findsNothing);
    app.watch.add({
      'videoId': 'M7lc1UVf-VE',
      'position': 21,
      'updatedAt': 1000,
      'serverTime': 1000,
      'playing': false
    });
    await capture('08-watch-shared');
    expect(find.text('Play for both'), findsOneWidget);
    expect(find.text('Video area (test fixture)'), findsOneWidget);
    app.watch.add({
      'videoId': 'M7lc1UVf-VE',
      'position': 22,
      'updatedAt': 2000,
      'serverTime': 2000,
      'playing': true
    });
    await tester.pump();
    expect(find.text('Pause for both'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await app.watch.close();
  });
}
