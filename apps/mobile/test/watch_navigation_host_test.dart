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
    testWidgets('same Watch player in fullscreen and mini through $initial and back', (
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
      await tester.pumpWidget(
        MaterialApp(
          theme: buildPairzeeTheme(Brightness.light),
          home: Builder(
            builder: (context) => Scaffold(
              appBar: AppBar(toolbarHeight: 70, title: const Text('Pairzee')),
              body: WatchNavigationHost(
                appState: app,
                obscuresWatch: obscured,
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
                              onPressed: () => showDialog<void>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: const Text('Overlay'),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(ctx),
                                      child: const Text('Close overlay'),
                                    ),
                                  ],
                                ),
                              ),
                              child: const Text('Show overlay'),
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
        lessThan(tester.getTopLeft(find.text('Show overlay')).dy),
      );
      expect(find.byType(_PlayerProbe), findsNothing);
      app.syncVideo();
      await tester.pump();
      final player = find.byType(_PlayerProbe);
      expect(player, findsOneWidget);
      final original = tester.state(player);
      expect(tester.getSize(player).width, greaterThanOrEqualTo(200));
      expect(tester.getSize(player).height, greaterThanOrEqualTo(200));

      await tester.tap(find.byTooltip('Full screen'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Exit full screen'), findsOneWidget);
      expect(tester.state(player), same(original));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Full screen'), findsOneWidget);
      expect(find.text('Paste a YouTube link'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Paste a YouTube link'), findsNothing);
      expect(find.byTooltip('Hide video on this phone'), findsOneWidget);
      expect(tester.state(player), same(original));

      final targetTabs = initial == 'Find Pair'
          ? ['Find Pair', 'Profile']
          : ['Profile', 'Find Pair'];
      for (final tab in targetTabs) {
        await tester.tap(find.text(tab));
        await tester.pump();
        expect(find.text('Current: $tab'), findsOneWidget);
        expect(find.text('Paste a YouTube link'), findsNothing);
        expect(find.byTooltip('Pause for both'), findsOneWidget);
        expect(tester.state(player), same(original));
        final viewport = tester.getRect(player);
        expect(viewport.top, greaterThanOrEqualTo(0));
        expect(viewport.bottom, lessThan(tester.view.physicalSize.height - 69));
      }

      // Pause stays local while a delayed playing snapshot races the request.
      await tester.tap(find.byTooltip('Pause for both'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Play for both'), findsOneWidget);
      app.syncVideo(playing: true, stamp: 1500);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Play for both'), findsOneWidget);

      // Keep consuming partner updates while docked.
      app.syncVideo(playing: false, stamp: 2000);
      await tester.pumpAndSettle();
      expect(tester.state(player), same(original));
      expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
      expect(find.byIcon(Icons.pause_rounded), findsNothing);

      // Do not paint through a full-screen call or modal route.
      obscured.value = true;
      await tester.pump();
      expect(player, findsNothing);
      expect(
        tester.state(find.byType(_PlayerProbe, skipOffstage: false)),
        same(original),
      );
      obscured.value = false;
      await tester.pump();
      expect(tester.state(player), same(original));
      final beforeDrag = tester.getTopLeft(player);
      await tester.drag(find.text('Drag to move'), const Offset(-45, -60));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(player).dy, lessThan(beforeDrag.dy));
      // A system-triggered route can arrive even if the mini-player covers the
      // fixture's route button. Exercise occlusion without tapping through it.
      tester.widget<TextButton>(find.widgetWithText(TextButton, 'Show overlay'))
          .onPressed!();
      await tester.pumpAndSettle();
      expect(find.text('Overlay'), findsOneWidget);
      expect(player, findsNothing);
      await tester.tap(find.text('Close overlay'));
      await tester.pumpAndSettle();
      expect(tester.state(player), same(original));

      await tester.tap(find.text('Drag to move'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Exit full screen'), findsOneWidget);
      expect(tester.state(player), same(original));
      expect(find.byTooltip('Play for both'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Open this video in YouTube'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Hide video on this phone'));
      await tester.pump();
      expect(player, findsNothing);
      await tester.tap(find.text('Pair Space'));
      await tester.pump();
      await tester.tap(find.text('Watch'));
      await tester.pumpAndSettle();
      expect(tester.state(player), same(original));
      expect(find.text('Paste a YouTube link'), findsOneWidget);
      app.leavePair();
      await tester.pump();
      expect(find.byType(_PlayerProbe, skipOffstage: false), findsNothing);
      expect(original.mounted, false);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await app.watch.close();
      app.dispose();
      obscured.dispose();
    });
  }
}
