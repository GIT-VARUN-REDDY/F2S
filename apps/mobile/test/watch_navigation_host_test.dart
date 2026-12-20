import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/pair/watch_tab.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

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
  for (final initial in ['Find Pair', 'Profile']) {
    testWidgets('rounded Watch modes follow app screens and dismiss ($initial layout)', (
      tester,
    ) async {
      tester.view
        ..physicalSize = initial == 'Profile'
            ? const Size(360, 640)
            : const Size(390, 720)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final app = _TestApp()
        ..pair = PairDto.fromJson({
          'id': 'local-pair',
          'partner': {'id': 'b', 'name': 'QA Two'},
        }, 'a')
        ..socketConnected = true;
      final obscured = ValueNotifier(false);
      final nativePip = ValueNotifier(false);
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) => PairzeeWatchLayer(child: child!),
          theme: buildPairzeeTheme(Brightness.light),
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
                    final tabs = ['Find Pair', 'Pair Space', 'Profile'];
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
                      (2, 'Profile'),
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
        ),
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

      final rounded = find.byKey(const ValueKey('watch-rounded-player'));
      expect(tester.widget<ClipRRect>(rounded).borderRadius,
          BorderRadius.circular(24));
      await tester.tap(find.byTooltip('Full screen'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Exit full screen'), findsOneWidget);
      expect(tester.state(player), same(original));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Paste a YouTube link'), findsOneWidget);
      expect(find.byKey(const ValueKey('watch-mini-seek')), findsNothing);
      expect(find.byTooltip('Full screen'), findsOneWidget);

      final preview = find.byKey(const ValueKey('watch-mini-preview'));
      final slider = find.byKey(const ValueKey('watch-mini-seek'));
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      expect(find.text('Current: Profile'), findsOneWidget);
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

      await tester.tap(preview);
      await tester.pumpAndSettle();
      final controls = find.byKey(const ValueKey('watch-mini-controls'));
      expect(controls, findsOneWidget);
      expect(slider, findsOneWidget);
      expect(player, findsNothing);
      final scrim = find.descendant(of: controls, matching: find.byType(ColoredBox));
      expect(tester.widget<ColoredBox>(scrim.first).color,
          Colors.black.withValues(alpha: .56));
      expect(find.textContaining('tap', findRichText: true), findsNothing);
      await tester.tapAt(tester.getTopLeft(preview) + const Offset(22, 22));
      await tester.pumpAndSettle();
      expect(controls, findsNothing);
      expect(slider, findsNothing);
      await tester.tap(preview);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Play video'));
      await tester.pumpAndSettle();
      expect(preview, findsNothing);
      expect(slider, findsNothing);
      expect(find.byTooltip('Exit full screen'), findsOneWidget);
      expect(tester.getSize(player).width, greaterThanOrEqualTo(200));
      expect(tester.getSize(player).height, greaterThanOrEqualTo(200));
      expect(tester.widget<ClipRRect>(rounded).borderRadius,
          BorderRadius.circular(24));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Current: Profile'), findsOneWidget);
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
      expect(find.text('Call in progress'), findsOneWidget);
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

      final handle = find.byKey(const ValueKey('watch-mini-handle'));
      final beforeDrag = tester.getTopLeft(preview);
      await tester.drag(handle, const Offset(-35, -60));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(preview).dy, lessThan(beforeDrag.dy));
      expect(preview, findsOneWidget);

      app.syncVideo(playing: true, stamp: 2500);
      await tester.pumpAndSettle();
      expect(player, findsNothing);
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await gesture.moveBy(const Offset(0, 20));
      await tester.pumpAndSettle();
      final target = find.byKey(const ValueKey('watch-dismiss-target'));
      expect(target, findsOneWidget);
      await gesture.moveTo(tester.getCenter(target));
      await tester.pumpAndSettle();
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
    });
  }
}
