import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/pair/watch_tab.dart';
import 'package:pairzee/theme/pairzee_theme.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

class _WatchSocket implements io.Socket {
  final commands = <String, Completer<dynamic>>{};

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #timeout) return this;
    if (invocation.memberName == #emitWithAckAsync) {
      final event = invocation.positionalArguments.first as String;
      if (event == 'watch:sync') {
        return Future<dynamic>.value({'ok': true, 'data': {'updatedAt': 0}});
      }
      return (commands[event] = Completer<dynamic>()).future;
    }
    return null;
  }

  void reply(String event, {required bool playing, required int stamp}) {
    commands.remove(event)!.complete({
      'ok': true,
      'data': {
        'videoId': 'M7lc1UVf-VE',
        'playing': playing,
        'position': 15,
        'updatedAt': stamp,
        'serverTime': stamp,
      },
    });
  }
}

class _TestApp extends AppState {
  final watch = StreamController<Map<String, dynamic>>.broadcast();
  @override
  Stream<Map<String, dynamic>> get onWatchState => watch.stream;

  void syncVideo({bool playing = true, int stamp = 1000}) => watch.add({
    'videoId': 'M7lc1UVf-VE',
    'position': 15,
    'updatedAt': stamp,
    'serverTime': stamp,
    'playing': playing,
  });

  void leavePair() {
    pair = null;
    setTab(0);
  }
}

class _PlayerProbe extends StatefulWidget {
  const _PlayerProbe();
  @override
  State<_PlayerProbe> createState() => _PlayerProbeState();
}

class _PlayerProbeState extends State<_PlayerProbe> {
  @override
  Widget build(BuildContext context) => const ColoredBox(color: Colors.black);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final fonts = Platform.environment['PAIRZEE_SCREENSHOT_FONT_DIR'];
    if (Platform.environment['PAIRZEE_WATCH_MINI_SCREENSHOTS'] == null ||
        fonts == null) {
      return;
    }
    final regular = File('$fonts/Roboto-Regular.ttf');
    final icons = File('$fonts/MaterialIcons-Regular.otf');
    if (regular.existsSync()) {
      for (final family in ['Ahem', 'Roboto']) {
        await (FontLoader(family)
          ..addFont(regular.readAsBytes().then(ByteData.sublistView))).load();
      }
    }
    if (icons.existsSync()) {
      await (FontLoader('MaterialIcons')
        ..addFont(icons.readAsBytes().then(ByteData.sublistView))).load();
    }
  });

  for (final initial in ['Find Pair', 'Settings']) {
    testWidgets('rounded Watch modes follow app screens and dismiss ($initial layout)', (
      tester,
    ) async {
      tester.view
        ..physicalSize = initial == 'Settings'
            ? const Size(382, 640)
            : const Size(390, 720)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final defaultSize = tester.view.physicalSize;
      final orientations = <List<Object?>>[];
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          orientations.add(List<Object?>.from(call.arguments as List));
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
      final socket = _WatchSocket();
      final app = _TestApp()
        ..socket = socket
        ..pair = PairDto.fromJson({
          'id': 'local-pair',
          'partner': {'id': 'b', 'name': 'QA Two'},
        }, 'a')
        ..socketConnected = true;
      final obscured = ValueNotifier(false);
      final nativePip = ValueNotifier(false);
      final captureKey = GlobalKey();
      Future<void> capturePreview(String suffix) async {
        final output = Platform.environment['PAIRZEE_WATCH_MINI_SCREENSHOTS'];
        if (output == null) return;
        await tester.runAsync(() async {
          final boundary = captureKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 2);
          try {
            final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
            await Directory(output).create(recursive: true);
            await File('$output/mini-${initial.toLowerCase().replaceAll(' ', '-')}-$suffix.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }
      await tester.pumpWidget(
        RepaintBoundary(key: captureKey, child: MaterialApp(
          debugShowCheckedModeBanner: false,
          builder: (_, child) => PairzeeWatchLayer(child: child!),
          theme: buildPairzeeTheme(initial == 'Settings' ? Brightness.dark : Brightness.light),
          home: Builder(
            builder: (context) => Scaffold(
              appBar: AppBar(toolbarHeight: 70, title: const Text('Pairzee')),
              body: WatchNavigationHost(
                appState: app,
                obscuresWatch: obscured,
                nativePip: nativePip,
                playerPlaceholderBuilder: (context, id) => const _PlayerProbe(),
                page: ListenableBuilder(
                  listenable: app,
                  builder: (context, _) {
                    final tabs = ['Find Pair', 'Pair Space', 'Settings'];
                    return Center(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Current: ${tabs[app.activeTab]}'),
                            const WatchControlsSlot(),
                            TextButton(
                              onPressed: () => app.setPairSubTab(3),
                              child: const Text('Watch'),
                            ),
                            TextButton(
                              onPressed: () async {
                                app.setChatOpen(true);
                                await showModalBottomSheet<void>(
                                  context: context,
                                  builder: (ctx) => SizedBox(
                                    height: 250,
                                    child: Column(children: [
                                      const Text('Chat screen'),
                                      TextButton(onPressed: () => Navigator.pop(ctx),
                                          child: const Text('Close chat')),
                                    ]),
                                  ),
                                );
                                app.setChatOpen(false);
                              },
                              child: const Text('Show chat'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              bottomNavigationBar: SizedBox(
                height: 70,
                child: Row(
                  children: [
                    for (final pair in [
                      (0, 'Find Pair'),
                      (1, 'Pair Space'),
                      (2, 'Settings'),
                    ])
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => app.setTab(pair.$1),
                          child: Center(
                            child: Text(
                              pair.$2,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        )),
      );

      // Receiving a shared event does not surprise a partner who has
      // never opened Watch Together on this device.
      app.syncVideo();
      await tester.pump();
      expect(find.byType(_PlayerProbe), findsNothing);

      await tester.tap(find.text('Pair Space'));
      await tester.pump();
      await tester.tap(find.text('Watch'));
      await tester.pump();
      final card = find.byKey(const ValueKey('watch-controls-card'));
      final input = find.text('Paste a YouTube link');
      expect(card, findsOneWidget);
      expect(find.descendant(of: card, matching: input), findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text('Load for both')),
        findsOneWidget,
      );
      expect(
        tester.getRect(card).bottom,
        lessThan(tester.getTopLeft(find.text('Show chat')).dy),
      );
      expect(find.byType(_PlayerProbe), findsNothing);
      app.syncVideo();
      await tester.pumpAndSettle();
      final player = find.byType(_PlayerProbe);
      expect(player, findsOneWidget);
      final original = tester.state(player);
      expect(tester.getSize(player).width, greaterThanOrEqualTo(200));
      final inlineSize = tester.getSize(player);
      expect(inlineSize.height, greaterThanOrEqualTo(200));
      final slot = find.byKey(const ValueKey('watch-inline-scroll-slot'));
      expect(slot, findsOneWidget);
      final status = tester.widget<Text>(
        find.byKey(const ValueKey('watch-playback-status')),
      );
      expect(status.style?.fontSize, lessThan(18));
      expect(status.style?.decoration, TextDecoration.none);
      final scroll = tester.state<ScrollableState>(
        find.ancestor(of: slot, matching: find.byType(Scrollable)).first,
      );
      final originalTop = tester.getTopLeft(player).dy;
      final scrollBy = scroll.position.maxScrollExtent.clamp(0.0, 32.0).toDouble();
      expect(scrollBy, greaterThan(0));
      scroll.position.jumpTo(scrollBy);
      await tester.pump();
      expect(tester.getTopLeft(player).dy, closeTo(originalTop - scrollBy, 1));
      scroll.position.jumpTo(0);
      await tester.pump();

      await tester.tap(find.byTooltip('Pause for both'));
      await tester.pumpAndSettle();
      expect(socket.commands.containsKey('watch:pause'), isTrue);
      expect(find.byTooltip('Play for both'), findsOneWidget);
      app.syncVideo(playing: true, stamp: 1000);
      app.syncVideo(playing: true, stamp: 1100);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Play for both'), findsOneWidget);
      socket.reply('watch:pause', playing: false, stamp: 1200);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Play for both'));
      await tester.pump();
      app.syncVideo(playing: false, stamp: 1300);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Pause for both'), findsOneWidget);
      socket.reply('watch:play', playing: true, stamp: 1500);
      app.syncVideo(playing: true, stamp: 1500);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Pause for both'), findsOneWidget);

      final rounded = find.byKey(const ValueKey('watch-rounded-player'));
      expect(tester.widget<ClipRRect>(rounded).borderRadius,
          BorderRadius.circular(24));
      await tester.tap(find.byTooltip('Full screen'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Exit full screen'), findsOneWidget);
      expect(orientations.last, ['DeviceOrientation.landscapeLeft']);
      tester.view.physicalSize = Size(defaultSize.height, defaultSize.width);
      await tester.pumpAndSettle();
      expect(tester.getSize(player).aspectRatio, closeTo(16 / 9, .001));
      expect(tester.state(player), same(original));
      await capturePreview('watch-landscape');
      await tester.tap(find.byTooltip('Auto-rotate off'));
      await tester.pumpAndSettle();
      expect(orientations.last, isEmpty);
      expect(find.byTooltip('Auto-rotate on'), findsOneWidget);
      tester.view.physicalSize = defaultSize;
      await tester.pumpAndSettle();
      expect(tester.state(player), same(original));
      await tester.tap(find.byTooltip('Auto-rotate on'));
      await tester.pumpAndSettle();
      expect(orientations.last, ['DeviceOrientation.landscapeLeft']);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(orientations.last, isEmpty);
      expect(find.text('Paste a YouTube link'), findsOneWidget);
      expect(find.byKey(const ValueKey('watch-mini-seek')), findsNothing);
      expect(find.byTooltip('Full screen'), findsOneWidget);

      final preview = find.byKey(const ValueKey('watch-mini-preview'));
      final slider = find.byKey(const ValueKey('watch-mini-seek'));
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Current: Settings'), findsOneWidget);
      expect(find.text('Paste a YouTube link'), findsNothing);
      expect(slider, findsNothing);
      expect(find.byTooltip('Play video'), findsNothing);
      expect(find.byTooltip('Full screen'), findsNothing);
      expect(find.byTooltip('Pause for both'), findsNothing);
      expect(find.byType(_PlayerProbe, skipOffstage: false), findsNothing);
      expect(original.mounted, isFalse);
      expect(tester.widget<ClipRRect>(rounded).borderRadius,
          BorderRadius.circular(22));
      final miniSize = tester.getSize(preview);
      expect(miniSize.width / miniSize.height, closeTo(16 / 9, .02));
      expect(find.byKey(const ValueKey('watch-inline-scroll-slot')), findsNothing);
      expect(find.byIcon(Icons.drag_handle_rounded), findsNothing);
      app.syncVideo(playing: false, stamp: 2000);
      await tester.pumpAndSettle();
      expect(preview, findsOneWidget);
      expect(tester.getSize(preview), miniSize);
      await tester.dragFrom(
        tester.getTopRight(preview) + const Offset(-15, 35),
        Offset(-tester.view.physicalSize.width, 0),
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(preview).dx, closeTo(-miniSize.width * .8, 1));
      await tester.tapAt(Offset(20, tester.getCenter(preview).dy));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      app.syncVideo(playing: true, stamp: 1999);
      await tester.pumpAndSettle();
      expect(preview, findsOneWidget);
      app.syncVideo(playing: true, stamp: 2100);
      await tester.pumpAndSettle();
      expect(preview, findsOneWidget);
      await capturePreview('controls-hidden');

      await tester.tap(preview);
      await tester.pumpAndSettle();
      final controls = find.byKey(const ValueKey('watch-mini-controls'));
      expect(controls, findsOneWidget);
      expect(tester.getRect(controls).overlaps(tester.getRect(preview)), isFalse);
      await capturePreview('visible-controls');
      expect(slider, findsOneWidget);
      expect(player, findsNothing);
      final scrim = find.descendant(of: controls, matching: find.byType(ColoredBox));
      expect(tester.widget<ColoredBox>(scrim.first).color,
          Colors.black.withValues(alpha: .56));
      expect(find.textContaining('tap', findRichText: true), findsNothing);
      expect(find.byTooltip('Back 10 seconds'), findsOneWidget);
      expect(find.byTooltip('Forward 10 seconds'), findsOneWidget);
      final maximize = find.byTooltip('Expand preview');
      expect(
        tester.getCenter(maximize).dy,
        closeTo(tester.getCenter(slider).dy, 2),
      );
      await tester.pump(const Duration(seconds: 2));
      expect(controls, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1200));
      await tester.pumpAndSettle();
      expect(controls, findsNothing);
      expect(slider, findsNothing);
      tester.view.physicalSize = const Size(350, 650);
      await tester.pumpAndSettle();
      await tester.tap(preview);
      await tester.pumpAndSettle();
      expect(
        tester.widget<IconButton>(find.byWidgetPredicate(
          (w) => w is IconButton && w.tooltip == 'Play video',
        )).onPressed,
        isNull,
      );
      tester.view.physicalSize = initial == 'Settings'
          ? const Size(382, 640)
          : const Size(390, 720);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Play video'));
      await tester.pumpAndSettle();
      final liveMini = find.byKey(const ValueKey('watch-live-mini-viewport'));
      expect(preview, findsNothing);
      expect(slider, findsOneWidget);
      expect(liveMini, findsOneWidget);
      expect(find.text('Current: Settings'), findsOneWidget);
      expect(find.byTooltip('Exit full screen'), findsNothing);
      expect(tester.getSize(player).width, greaterThanOrEqualTo(200));
      expect(tester.getSize(player).height, greaterThanOrEqualTo(200));
      expect(tester.getSize(liveMini).aspectRatio, closeTo(16 / 9, .01));
      expect(tester.getSize(liveMini), miniSize);
      expect(tester.getRect(controls).overlaps(tester.getRect(liveMini)), isFalse);
      final originalLive = tester.state(player);
      final liveAnchor = tester.getTopLeft(liveMini);
      await tester.drag(liveMini, const Offset(0, -45));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(liveMini), liveAnchor, reason: 'Expanded mode does not drag');
      await tester.pump(const Duration(milliseconds: 2600));
      expect(controls, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 420));
      await tester.pumpAndSettle();
      expect(controls, findsNothing);
      expect(tester.state(player), same(originalLive));
      expect(tester.getTopLeft(liveMini), liveAnchor);
      await capturePreview('in-place-playback');

      await tester.tap(liveMini);
      await tester.pumpAndSettle();
      expect(controls, findsOneWidget);
      expect(find.byTooltip('Pause video'), findsOneWidget);
      expect(tester.getRect(controls).overlaps(tester.getRect(liveMini)), isFalse);
      expect(tester.state(player), same(originalLive));
      await tester.tap(find.byTooltip('Pause video'));
      await tester.pumpAndSettle();
      expect(socket.commands.containsKey('watch:pause'), isTrue);
      socket.reply('watch:pause', playing: false, stamp: 2200);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Play video'), findsOneWidget);
      expect(tester.getSize(liveMini), miniSize);
      expect(tester.state(player), same(originalLive));

      await tester.tap(find.byTooltip('Play video'));
      await tester.pumpAndSettle();
      expect(socket.commands.containsKey('watch:play'), isTrue);
      socket.reply('watch:play', playing: true, stamp: 2300);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Pause video'), findsOneWidget);
      expect(tester.state(player), same(originalLive));
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      final liveSize = tester.getSize(liveMini);
      for (final edge in [15.0, defaultSize.width - 1]) {
        final drag = await tester.startGesture(tester.getCenter(liveMini));
        await tester.pump(const Duration(milliseconds: 550));
        await drag.moveTo(Offset(edge, tester.getCenter(liveMini).dy));
        await tester.pump();
        expect(tester.state(player), same(originalLive));
        await drag.up();
        await tester.pumpAndSettle();
        expect(liveMini, findsOneWidget);
        expect(tester.state(player), same(originalLive));
        expect(tester.getTopLeft(liveMini).dx, greaterThanOrEqualTo(0));
        expect(tester.getTopRight(liveMini).dx, lessThanOrEqualTo(defaultSize.width));
      }

      app.syncVideo(playing: false, stamp: 2400);
      await tester.pumpAndSettle();
      for (final left in [true, false]) {
        final drag = await tester.startGesture(tester.getCenter(liveMini));
        await tester.pump(const Duration(milliseconds: 550));
        await drag.moveTo(Offset(left ? 15 : defaultSize.width - 1,
            tester.getCenter(liveMini).dy));
        await drag.up();
        await tester.pumpAndSettle();
        expect(preview, findsOneWidget);
        expect(player, findsNothing);
        expect(tester.getSize(preview), liveSize);
        expect(tester.getTopLeft(preview).dx,
            closeTo(left ? -liveSize.width * .8 : defaultSize.width - liveSize.width * .2, 1));
        await tester.tapAt(Offset(left ? 22 : defaultSize.width - 22,
            tester.getCenter(preview).dy));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pumpAndSettle();
        expect(liveMini, findsOneWidget);
        expect(tester.getSize(liveMini), liveSize);
        expect(controls, findsNothing);
      }

      app.setTab(1);
      await tester.pumpAndSettle();
      app.setTab(2);
      await tester.pumpAndSettle();
      await tester.tap(preview);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Expand preview'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Exit full screen'), findsOneWidget);
      expect(orientations.last, ['DeviceOrientation.landscapeLeft']);
      expect(find.byTooltip('Auto-rotate off'), findsOneWidget);
      expect(liveMini, findsNothing);
      expect(tester.widget<ClipRRect>(rounded).borderRadius,
          BorderRadius.circular(24));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(orientations.last, isEmpty);
      expect(find.text('Current: Settings'), findsOneWidget);
      expect(preview, findsOneWidget);
      expect(player, findsNothing);

      tester.widget<TextButton>(find.widgetWithText(TextButton, 'Show chat')).onPressed!();
      await tester.pumpAndSettle();
      expect(find.text('Chat screen'), findsOneWidget);
      expect(preview, findsOneWidget);
      expect(player, findsNothing);
      await tester.tap(preview);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Expand preview'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Exit full screen'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Chat screen'), findsOneWidget);
      expect(preview, findsOneWidget);
      expect(player, findsNothing);
      await tester.tap(find.text('Close chat'));
      await tester.pumpAndSettle();

      obscured.value = true;
      await tester.pumpAndSettle();
      expect(preview, findsOneWidget);
      expect(player, findsNothing);
      expect(find.text('Call in progress'), findsNothing);
      await tester.tap(preview);
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(find.byWidgetPredicate((w) => w is IconButton && w.tooltip == 'Expand preview')).onPressed, isNull);
      nativePip.value = true;
      await tester.pumpAndSettle();
      expect(preview, findsNothing);
      nativePip.value = false;
      obscured.value = false;
      await tester.pumpAndSettle();
      expect(preview, findsOneWidget);

      final handle = preview;
      await tester.dragFrom(
        tester.getTopLeft(preview) + const Offset(15, 36),
        Offset(tester.view.physicalSize.width - 35, 0),
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(preview).dx,
          closeTo(tester.view.physicalSize.width - tester.getSize(preview).width * .2, 1));
      await tester.tapAt(Offset(tester.view.physicalSize.width - 22, tester.getCenter(preview).dy));
      await tester.pumpAndSettle();
      expect(tester.getTopRight(preview).dx,
          lessThanOrEqualTo(tester.view.physicalSize.width));
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      final beforeDrag = tester.getTopLeft(preview);
      await tester.drag(handle, const Offset(0, -60));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(preview).dy, lessThan(beforeDrag.dy));
      expect(preview, findsOneWidget);

      app.syncVideo(playing: true, stamp: 2500);
      await tester.pumpAndSettle();
      expect(player, findsNothing);
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 550));
      await gesture.moveBy(const Offset(0, 20));
      await tester.pumpAndSettle();
      final target = find.byKey(const ValueKey('watch-dismiss-target'));
      expect(target, findsOneWidget);
      await gesture.moveTo(tester.getCenter(target));
      await tester.pumpAndSettle();
      await capturePreview('drag-to-dismiss');
      await gesture.up();
      await tester.pumpAndSettle();
      expect(preview, findsNothing);

      app.setPairSubTab(3);
      app.setTab(1);
      await tester.pumpAndSettle();
      expect(player, findsOneWidget);
      expect(find.text('Paste a YouTube link'), findsOneWidget);
      expect(find.byTooltip('Play for both'), findsOneWidget);
      final reopened = tester.state(player);
      app.leavePair();
      await tester.pumpAndSettle();
      expect(find.byType(_PlayerProbe, skipOffstage: false), findsNothing);
      expect(reopened.mounted, false);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await app.watch.close();
      app.dispose();
      obscured.dispose();
      nativePip.dispose();
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }
}
