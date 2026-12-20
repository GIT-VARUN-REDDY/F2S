import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/growth.dart';
import 'package:pairzee/features/discover/discover_screen.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/main.dart';
import 'package:pairzee/features/pair/pair_space_screen.dart';
import 'package:pairzee/theme/pairzee_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/cinematic_capture_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await loadCaptureEmoji();
    final engineArtifacts =
        File(Platform.resolvedExecutable).parent.parent.parent;
    final fonts = Platform.environment['PAIRZEE_SCREENSHOT_FONT_DIR'] ??
        '${engineArtifacts.path}/material_fonts';
    if (!File('$fonts/Roboto-Regular.ttf').existsSync()) return;
    final roboto = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium', 'Bold', 'Black']) {
      roboto.addFont(File('$fonts/Roboto-$weight.ttf')
          .readAsBytes()
          .then((bytes) => ByteData.sublistView(bytes)));
    }
    await roboto.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(File('$fonts/MaterialIcons-Regular.otf')
          .readAsBytes()
          .then((bytes) => ByteData.sublistView(bytes)));
    await icons.load();
  });

  testWidgets('phone layouts, auth navigation and signed-in exit', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'pairzee.discover_tutorial.fixture': true,
    });
    tester.platformDispatcher.platformBrightnessTestValue =
        Platform.environment['PAIRZEE_CAPTURE_DARK'] == '1'
            ? Brightness.dark
            : Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final state = AppState()
      ..themeMode = Platform.environment['PAIRZEE_CAPTURE_DARK'] == '1'
          ? ThemeMode.dark : ThemeMode.light;
    final surface = GlobalKey();

    Future<void> capture(String name) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: name);
      final output = Platform.environment['PAIRZEE_SCREENSHOT_DIR'];
      if (output == null) return;
      if (name == '02-sign-in' || name == '12-compact-dark-sign-in') {
        await settleCinematicArt(tester, {
          'assets/art/welcome.webp',
          'assets/google-sign-in-logo.png',
        });
      }
      if (name == '08-pair-space-games') {
        expect(find.text('Play Together'), findsOneWidget);
        await settleCinematicArt(tester, {
          'assets/art/pair-cinematic-scene.webp',
          'assets/art/pair-cinematic-tictactoe.webp',
          'assets/art/pair-cinematic-chess.webp',
        });
      }
      if (name == '08f-games-invite-colors') {
        await settleCinematicArt(tester, {
          'assets/art/game-mancala.webp',
          'assets/art/game-battleship.webp',
        });
      }
      if (name == '09-pair-space-draw') {
        await settleCinematicArt(tester, {'assets/art/pair-cinematic-draw.webp'});
      }
      if (name == '10-pair-space-watch') {
        await settleCinematicArt(tester, {'assets/art/pair-cinematic-watch.webp'});
      }
      await tester.runAsync(() async {
        final boundary = surface.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
        final frame = await boundary.toImage(pixelRatio: 2);
        try {
          final data = await frame.toByteData(format: ui.ImageByteFormat.png);
          await Directory(output).create(recursive: true);
          await File('$output/$name.png')
              .writeAsBytes(data!.buffer.asUint8List());
        } finally {
          frame.dispose();
        }
      });
    }

    await tester.pumpWidget(
      RepaintBoundary(
        key: surface,
        child: PairzeeApp(appState: state, checkForUpdates: false),
      ),
    );
    await capture('01-startup');
    state.booted = true;
    state.setTab(0);
    await capture('02-sign-in');
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Continue with email'));
    await capture('02b-email-sign-in');
    expect(find.text('Email address'), findsOneWidget);
    expect(find.text('Send sign-in code'), findsOneWidget);
    expect(find.text('Password'), findsNothing);

    state.user = UserMe.fromJson({'id': 'fixture', 'name': 'Ari'});
    state.setTab(0);
    for (final (step, label) in [
      (1, 'basics'),
      (2, 'photos'),
      (3, 'interests'),
      (4, 'location'),
    ]) {
      await capture('03$step-$label');
      if (step < 4) await tester.tap(find.text('Continue'));
    }

    state.user = UserMe.fromJson({
      'id': 'fixture',
      'name': 'Ari',
      'email': 'fixture@example.com',
      'onboarded': true,
      'city': 'A city name long enough to need truncation on a narrow phone',
    });
    state.setTab(1);
    await capture('04-pair-space-locked');
    expect(find.text('Your Pair Space is locked'), findsOneWidget);
    await tester.tap(find.byTooltip('Account options'));
    await capture('04a-account-menu');
    await tester.tap(find.text('Settings').last);
    await capture('05-settings-general');
    expect(find.text('General'), findsOneWidget);
    await tester.tap(find.text('Profile settings'));
    await capture('05b-profile-settings');
    final editPhoto =
        find.byKey(const ValueKey('change-primary-profile-photo'));
    final profilePhoto =
        find.descendant(of: editPhoto, matching: find.byType(AvatarBadge));
    expect(tester.widget<AvatarBadge>(profilePhoto).showPresence, isFalse);
    expect(tester.widget<InkWell>(editPhoto).onTap, isNotNull);
    state.setTab(0);
    await capture('06-discover');
    expect(find.text('Filters'), findsOneWidget);
    await tester.tap(find.text('Filters'));
    await capture('07-discover-filters');
    expect(find.text('Reset filters'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 350));

    if (Platform.environment['PAIRZEE_CINEMATIC_CAPTURE'] == '1') {
      state.socket = CaptureRoomSocket();
      state.socketConnected = true;
    }
    state.pair = PairDto.fromJson({
      'id': 'example-pair',
      'partner': {'id': 'partner', 'name': 'Nila', 'isOnline': true},
    }, 'fixture');
    state.setTab(1);
    state.user = state.user!.withPairId('example-pair');
    await capture('08-pair-space-games');
    {
      final navBrand = find.byKey(const ValueKey('navbar-brand'));
      final navHeader =
          find.ancestor(of: navBrand, matching: find.byType(PreferredSize));
      expect(
          tester.getCenter(navBrand).dy,
          closeTo(tester.getCenter(find.byIcon(Icons.notifications_outlined)).dy,
              .01));
      expect(tester.widget<PreferredSize>(navHeader).preferredSize.height,
          closeTo(72, .01));
      expect(tester.widget<PairzeeLogo>(navBrand).height,
          closeTo(34, .01));
    }
    expect(find.byIcon(Icons.chat_bubble_outline_rounded), findsOneWidget);
    expect(find.bySemanticsLabel('Unread chat'), findsNothing);
    state.receiveChatMessage(ChatMessageDto.fromJson({
      'id': 'm1',
      'pairId': 'example-pair',
      'senderId': 'partner',
      'kind': 'text',
      'text': 'Hey',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    }));
    final semantics = tester.ensureSemantics();
    await capture('08b-pair-space-unread');
    expect(find.byType(ChatUnreadDot), findsOneWidget);
    expect(find.bySemanticsLabel('Unread chat'), findsWidgets);
    state.setChatOpen(true);
    state.setChatOpen(false);
    await tester.pump();
    expect(find.bySemanticsLabel('Unread chat'), findsNothing);
    semantics.dispose();
    state.receivePartnerMood({'userId': 'partner', 'mood': 'adventure'});
    final capturing = Platform.environment['PAIRZEE_CINEMATIC_CAPTURE'] == '1';
    final pairScroll = find.descendant(
      of: find.byType(PairSpaceScreen), matching: find.byType(Scrollable),
    ).first;
    if (capturing) {
      await tester.pump();
      await tester.scrollUntilVisible(find.text('Nila: Feeling adventurous'),
          220, scrollable: pairScroll, maxScrolls: 32);
    }
    await capture('08c-pair-space-legacy-mood');
    expect(find.text('Nila: Feeling adventurous'), findsOneWidget);
    expect(find.textContaining('feeling feeling'), findsNothing);
    state.receivePartnerMood({'userId': 'partner', 'mood': 'happy'});
    await capture('08d-pair-space-partner-happy');
    expect(find.text('Nila is feeling happy'), findsOneWidget);
    state.receivePartnerMood({'userId': 'partner', 'mood': 'sad'});
    await capture('08e-pair-space-partner-sad');
    expect(find.text('Nila is feeling sad'), findsOneWidget);
    state.receivePartnerMood({'userId': 'partner', 'mood': null});
    await tester.pump();
    expect(find.text('Nila is feeling sad'), findsNothing);
    if (capturing) {
      await tester.scrollUntilVisible(find.text('Fleet Hunt'), -160,
          scrollable: pairScroll, maxScrolls: 18);
      await capture('08f-games-invite-colors');
      tester.state<ScrollableState>(pairScroll).position.jumpTo(0);
      await tester.pump();
    }
    state.setPairSubTab(2);
    await capture('09-pair-space-draw');
    state.setPairSubTab(3);
    await capture('10-pair-space-watch');
    if (capturing) {
      await tester.tap(find.byTooltip('Account options'));
      await capture('10-menu-with-settings');
      await tester.tap(find.text('Settings').last);
      await capture('10a-paired-settings-mood');
      final appearance = find.text('Appearance');
      await tester.ensureVisible(appearance);
      await capture('10b-paired-settings-appearance');
      final profileScroll = find.ancestor(
        of: appearance, matching: find.byType(Scrollable),
      ).first;
      tester.state<ScrollableState>(profileScroll).position.jumpTo(0);
      await tester.pump();
      final edit = find.text('Profile settings');
      await tester.tap(edit);
      await capture('10c-paired-profile-settings');
    }
    state.socket = null;
    state.socketConnected = false;
    state.pair = null;
    state.user = null;
    state.sessionError =
        'Could not reconnect to Pairzee. Check your connection and try again.';
    state.setTab(0);
    await capture('11-connection-retry');
    expect(find.text('Try again'), findsOneWidget);
    tester.view.physicalSize = const Size(320, 700);
    state.sessionError = null;
    state.themeMode = ThemeMode.dark;
    state.setTab(0);
    await capture('12-compact-dark-sign-in');
    state.user =
        UserMe.fromJson({'id': 'fixture', 'name': 'Ari', 'onboarded': true});
    state.setTab(2);
    await capture('13-compact-dark-profile');
    await tester.pumpWidget(const SizedBox.shrink());
    // Drain deferred I/O cleanup from the test binding's blocked HTTP requests.
    await tester.pump(const Duration(seconds: 35));
    await tester.pump();
  });
  for (final brightness in Brightness.values) {
    testWidgets('populated Discover glass at 320dp in ${brightness.name}',
        (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues(
          {'pairzee.discover_tutorial.viewer': true});
      final state = AppState()
        ..booted = true
        ..user = UserMe.fromJson({
          'id': 'viewer',
          'name': 'Ari',
          'onboarded': true,
          'city': 'Bengaluru',
        });
      final surface = GlobalKey();
      var loaded = 0;
      await tester.pumpWidget(RepaintBoundary(
        key: surface,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildPairzeeTheme(brightness),
          home: LiquidBackdrop(
              child: Scaffold(
            backgroundColor: Colors.transparent,
            body: DiscoverScreen(
                appState: state,
                loadRequests: () async => [],
                loadGrowth: () async => const GrowthStatus(enabled: false),
                loadPage: (
                    {minAge = 18,
                    maxAge = 80,
                    maxKm,
                    verifiedOnly = false,
                    onlineOnly = false,
                    genders = const <String>[],
                    interests = const <String>[],
                    cursor}) async {
                  loaded++;
                  return (
                    items: const <ProfileDto>[
                      ProfileDto(
                          id: 'nia',
                          name: 'Nia',
                          age: 23,
                          city: 'Bengaluru',
                          interests: ['Music', 'Art'],
                          sharedInterests: ['Art'],
                          bio: 'Late-night playlists and small adventures.',
                          verified: true,
                          isOnline: true,
                          compat: 86),
                      ProfileDto(
                          id: 'sam',
                          name: 'Sam',
                          age: 24,
                          city: 'Bengaluru',
                          interests: ['Film'],
                          compat: 76),
                    ],
                    nextCursor: null
                  );
                }),
          )),
        ),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));
      expect(loaded, 1);
      expect(find.text('Nia, 23'), findsOneWidget);
      expect(find.text('Filters'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final path = Platform.environment['PAIRZEE_SCREENSHOT_DIR'];
      if (path != null) {
        await tester.runAsync(() async {
          final boundary = surface.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
          final picture = await boundary.toImage(pixelRatio: 2);
          try {
            final data =
                await picture.toByteData(format: ui.ImageByteFormat.png);
            await Directory(path).create(recursive: true);
            await File('$path/discover-${brightness.name}.png')
                .writeAsBytes(data!.buffer.asUint8List());
          } finally {
            picture.dispose();
          }
        });
      }
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    });
  }
}
