import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/growth.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/pair/chat_sheet.dart';
import 'package:pairzee/features/pair/games_hub.dart';
import 'package:pairzee/features/pair/pair_space_screen.dart';
import 'package:pairzee/features/pair/whiteboard_tab.dart';
import 'package:pairzee/theme/pairzee_theme.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import 'fixtures/cinematic_capture_support.dart';

class _LocalSocket extends Fake implements io.Socket {
  final invites = <Object?>[];

  @override
  bool get connected => true;

  @override
  void emitWithAck(String event, dynamic data,
      {Function? ack, bool binary = false}) {
    if (event == 'game:sync') {
      ack?.call({'ok': true, 'data': <String, dynamic>{}});
    } else {
      if (event == 'game:invite') invites.add(data);
      ack?.call({'ok': true});
    }
  }
}

class _App extends AppState {
  _App() {
    user = UserMe.fromJson({'id': 'me', 'name': 'Anya', 'pairId': 'local'});
    pair = PairDto.fromJson({
      'id': 'local',
      'partner': {'id': 'friend', 'name': 'Nila', 'isOnline': true}
    }, 'me');
    socket = _LocalSocket();
    socketConnected = true;
  }

  @override
  bool get drawConnected => true;

  @override
  Future<List<Map<String, dynamic>>> syncDrawBoard() async => [];

  @override
  bool sendDrawEvent(String event, [Map<String, dynamic>? payload]) => true;
}

Future<void> _fonts() async {
  final base = File(Platform.resolvedExecutable).parent.parent.parent;
  final path = '${base.path}/material_fonts';
  if (!File('$path/Roboto-Regular.ttf').existsSync()) return;
  final roboto = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium', 'Bold', 'Black']) {
    roboto.addFont(File('$path/Roboto-$weight.ttf')
        .readAsBytes()
        .then(ByteData.sublistView));
  }
  await roboto.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(File('$path/MaterialIcons-Regular.otf')
        .readAsBytes()
        .then(ByteData.sublistView));
  await icons.load();
  final emoji = File('/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
  if (emoji.existsSync()) {
    await (FontLoader('Noto Color Emoji')
          ..addFont(emoji.readAsBytes().then(ByteData.sublistView)))
        .load();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_fonts);
  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('xyz.luan/audioplayers.global'), (_) async => null);
    messenger.setMockMethodCallHandler(
        const MethodChannel('xyz.luan/audioplayers.global/events'),
        (_) async => null);
    messenger.setMockMethodCallHandler(
        const MethodChannel('xyz.luan/audioplayers'), (call) async {
      if (call.method == 'create') {
        final player = (call.arguments as Map)['playerId'];
        messenger.setMockMethodCallHandler(
            MethodChannel('xyz.luan/audioplayers/events/$player'),
            (_) async => null);
      }
      return null;
    });
  });
  for (final brightness in Brightness.values) {
    testWidgets('Roseglass actual pair layouts at 320dp: ${brightness.name}',
        (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final app = _App();
      final key = GlobalKey();
      Future<void> mount(Widget body) async {
        final theme = buildPairzeeTheme(brightness);
        await tester.pumpWidget(RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme.copyWith(
                textTheme: theme.textTheme.apply(
                    fontFamily: 'Roboto',
                    fontFamilyFallback: const ['Noto Color Emoji'])),
            home: Scaffold(body: SafeArea(child: body)),
          ),
        ));
      }

      Future<void> capture(String name) async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 360));
        expect(tester.takeException(), isNull);
        final path = Platform.environment['PAIRZEE_ROSEGLASS_PAIR_SHOTS'];
        if (path == null) return;
        if (name == 'pair-home') {
          await settleCinematicArt(tester, {'assets/art/pair-cinematic-scene.webp'});
        }
        if (name == 'arcade') {
          await settleCinematicArt(tester, {
            'assets/art/pair-cinematic-tictactoe.webp',
            'assets/art/pair-cinematic-chess.webp',
          });
        }
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final frame = await boundary.toImage(pixelRatio: 2);
          try {
            final bytes =
                await frame.toByteData(format: ui.ImageByteFormat.png);
            final directory = await Directory('$path/${brightness.name}')
                .create(recursive: true);
            await File('${directory.path}/$name.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
          } finally {
            frame.dispose();
          }
        });
      }

      await mount(ListenableBuilder(
        listenable: app,
        builder: (context, child) => PairSpaceScreen(
          appState: app,
          watchDocked: true,
          onStartCall: (_) {},
          loadGrowth: () async => const GrowthStatus(enabled: false),
        ),
      ));
      await capture('pair-home');
      expect(find.text('Anya & Nila'), findsOneWidget);
      final hero = find.byKey(const ValueKey('pair-cinematic-art'));
      final frame = tester.getSize(hero);
      expect(frame.aspectRatio, closeTo(2.10, .005));
      for (final (tab, skin) in [(2, 'draw'), (3, 'watch'), (0, 'scene')]) {
        app.setPairSubTab(tab);
        await tester.pump();
        expect(tester.getSize(hero), frame);
        await tester.pump(const Duration(milliseconds: 380));
        expect(find.byKey(ValueKey('assets/art/pair-cinematic-$skin.webp')),
            findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      await mount(SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: GamesHub(appState: app),
      ));
      await capture('arcade');
      expect(find.text('Play Together'), findsOneWidget);
      for (final game in kGames) {
        final tile = find.byKey(ValueKey('game-cover-${game.id}'));
        expect(tile, findsOneWidget);
        expect(find.text(game.label), findsOneWidget);
        final image = tester.widget<Image>(
          find.descendant(of: tile, matching: find.byType(Image)),
        );
        final asset = switch (game.id) {
          'tictactoe' => 'assets/art/pair-cinematic-tictactoe.webp',
          'chess' => 'assets/art/pair-cinematic-chess.webp',
          _ => game.coverAsset,
        };
        expect((image.image as AssetImage).assetName, asset);
      }
      final connect = find.bySemanticsLabel('Invite to Connect Four');
      await tester.ensureVisible(connect);
      await tester.tap(connect);
      await tester.pump();
      expect((app.socket! as _LocalSocket).invites, [
        {'game': 'connect4'}
      ]);
      await mount(SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: WhiteboardTab(appState: app),
      ));
      await tester.pump();
      final canvas = find.byKey(const Key('pairzee-draw-canvas'));
      final box = tester.getRect(canvas);
      await tester.dragFrom(
          box.topLeft + const Offset(42, 30), const Offset(125, 103));
      await capture('draw');
      expect(find.text('Draw Together'), findsOneWidget);
      ChatMessageDto sample(String id, String sender, String text,
              {String? reply}) =>
          ChatMessageDto.fromJson({
            'id': id,
            'pairId': 'local',
            'senderId': sender,
            'kind': 'text',
            'text': text,
            'createdAt': DateTime.now().toUtc().toIso8601String(),
            if (reply != null) 'replyToId': reply,
          });
      final chat = ChatSheet(
        appState: app,
        loadMessages: ({before}) async => (
          items: [
            sample('a02', 'me', 'I saved you a spot.', reply: 'a01'),
            sample('a01', 'friend', 'Watch something together?'),
          ],
          nextCursor: null,
          deliveryPreview: false,
        ),
      );
      // Mount through an actual route so keyboard insets are reserved once.
      await mount(Builder(
          builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (_) => chat,
                ),
                child: const Text('Open chat'),
              )));
      await tester.tap(find.text('Open chat'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await capture('chat');
      expect(find.text('I saved you a spot.'), findsOneWidget);
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      await capture('chat-ime');
      expect(find.byTooltip('Send message').hitTestable(), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      app.socket = null;
      app.dispose();
    });
  }
}
