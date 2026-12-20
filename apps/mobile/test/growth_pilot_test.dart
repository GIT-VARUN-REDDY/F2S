import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/growth.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/growth/private_invite.dart';
import 'package:pairzee/features/growth/same_brain_card.dart';
import 'package:pairzee/features/pair/pair_space_screen.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

GrowthStatus fixture({
  GrowthPick? mine,
  GrowthPick? other,
  bool partnerDone = false,
  int count = 0,
}) =>
    GrowthStatus.fromJson({
      'enabled': true,
      'today': {
        'id': 'test-prompt',
        'prompt': 'Rainy evening?',
        'choices': ['Chai and a movie', 'A long drive'],
        'mine':
            mine == null ? null : {'choice': mine.choice, 'guess': mine.guess},
        'partnerDone': partnerDone || other != null,
        'reveal': other == null
            ? null
            : {'choice': other.choice, 'guess': other.guess},
      },
      'weekCount': count,
    });

void narrowPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget harness(Widget child,
        {GlobalKey? capture, Brightness brightness = Brightness.light}) =>
    RepaintBoundary(
      key: capture,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildPairzeeTheme(brightness),
        home: Scaffold(body: child),
      ),
    );

Future<void> screenshot(WidgetTester tester, GlobalKey key, String name) async {
  final output = Platform.environment['PAIRZEE_GROWTH_SCREENSHOT_DIR'];
  if (output == null) return;
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(output).create(recursive: true);
      await File('$output/$name.png').writeAsBytes(png!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void main() {
  setUpAll(() async {
    final artifacts = File(Platform.resolvedExecutable).parent.parent.parent;
    final fonts = Platform.environment['PAIRZEE_SCREENSHOT_FONT_DIR'] ??
        '${artifacts.path}/material_fonts';
    if (!File('$fonts/Roboto-Regular.ttf').existsSync()) return;
    for (final (family, files) in [
      (
        'Roboto',
        ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']
      ),
      ('MaterialIcons', ['MaterialIcons-Regular.otf']),
    ]) {
      final loader = FontLoader(family);
      for (final name in files) {
        loader.addFont(
            File('$fonts/$name').readAsBytes().then(ByteData.sublistView));
      }
      await loader.load();
    }
  });

  test(
      'private invite codes accept clipboard links but reject other hosts and malformed codes',
      () {
    const code = 'ABCD2345';
    expect(parseGrowthInvite(' abcd2345 '), code);
    expect(parseGrowthInvite('https://pairzee.vercel.app/invite#$code'), code);
    expect(
        parseGrowthInvite(
            'https://pairzee.vercel.app.evil.example/invite#$code'),
        isNull);
    expect(
        parseGrowthInvite('https://pairzee.vercel.app/invite?name=one#$code'),
        isNull);
    expect(parseGrowthInvite('ABCD0125'), isNull);
    expect(growthInviteText(code), contains(code));
    expect(growthInviteText(code),
        contains('https://pairzee.vercel.app/invite#$code'));
  });

  test('only valid, mutually answered challenges expose partner picks', () {
    final before = fixture(other: (choice: 1, guess: 0)).today!;
    expect(before.partnerDone, isTrue);
    expect(before.reveal, isNull);
    final bad = fixture(
      mine: (choice: 0, guess: 0),
      other: (choice: 2, guess: -1),
    ).today!;
    expect(bad.reveal, isNull);
    final valid =
        fixture(mine: (choice: 0, guess: 1), other: (choice: 1, guess: 0));
    expect(valid.today!.reveal, (choice: 1, guess: 0));
  });

  testWidgets(
      'Pair Space exposes the card, locks two picks, then reveals on refresh',
      (tester) async {
    narrowPhone(tester);
    final capture = GlobalKey();
    final app = AppState()
      ..user = UserMe.fromJson({'id': 'one', 'name': 'Ari', 'pairId': 'pair'})
      ..pair = PairDto.fromJson({
        'id': 'pair',
        'partner': {'id': 'two', 'name': 'Nila'},
      }, 'one');
    GrowthPick? saved;
    GrowthPick? partner;
    Future<GrowthStatus> load() async =>
        fixture(mine: saved, other: partner, count: partner == null ? 0 : 1);
    await tester.pumpWidget(harness(
      PairSpaceScreen(
        appState: app,
        onStartCall: (_) {},
        loadGrowth: load,
        submitGrowth: (id, choice, guess) {
          expect(id, 'test-prompt');
          saved = (choice: choice, guess: guess);
          return load();
        },
      ),
      capture: capture,
    ));
    await tester.pumpAndSettle();
    expect(find.text('Same Brain?'), findsOneWidget);
    expect(find.text('Games'), findsWidgets);
    await tester.ensureVisible(find.text('Play today'));
    await tester.pump();
    await tester.tap(find.text('Play today'));
    await tester.pumpAndSettle();
    final save = find.text('Lock in picks');
    await tester.tap(find.text('Chai and a movie').first);
    await tester.ensureVisible(save);
    expect(
      tester
          .widget<PairzeeGradientButton>(
            find.ancestor(
                of: save, matching: find.byType(PairzeeGradientButton)),
          )
          .onPressed,
      isNull,
    );
    expect(saved, isNull);
    final guess = find.text('A long drive').last;
    await Scrollable.ensureVisible(tester.element(guess), alignment: 0.5);
    await tester.pumpAndSettle();
    expect(guess.hitTestable(), findsOneWidget);
    await tester.tap(guess);
    await tester.pumpAndSettle();
    await screenshot(tester, capture, '01-same-brain-picks');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(saved, (choice: 0, guess: 1));
    expect(find.textContaining('Both answers reveal'), findsOneWidget);
    expect(find.textContaining('Their pick:'), findsNothing);
    await screenshot(tester, capture, '02-same-brain-waiting');
    partner = (choice: 1, guess: 0);
    final refresh = find.byTooltip('Refresh challenge');
    await tester.ensureVisible(refresh);
    await tester.tap(refresh);
    await tester.pumpAndSettle();
    expect(find.text('You both guessed right!'), findsOneWidget);
    expect(find.text('1 challenge together this week'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await screenshot(tester, capture, '03-same-brain-reveal');
    await tester.pumpWidget(const SizedBox.shrink());
    app.dispose();
  });

  testWidgets(
      'waiting answers refresh in the foreground but never while paused',
      (tester) async {
    narrowPhone(tester);
    final capture = GlobalKey();
    var count = 0;
    await tester.pumpWidget(harness(
      SingleChildScrollView(
        child: SameBrainCard(load: () async {
          count++;
          return fixture(
            mine: (choice: 0, guess: 1),
            other: count <= 2 ? null : (choice: 1, guess: 0),
          );
        }),
      ),
      capture: capture,
      brightness: Brightness.dark,
    ));
    await tester.pumpAndSettle();
    expect(count, 1);
    await tester.pump(const Duration(seconds: 26));
    await tester.pumpAndSettle();
    expect(count, 2);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(minutes: 3));
    expect(count, 2);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(count, 3);
    expect(find.text('You both guessed right!'), findsOneWidget);
    await screenshot(tester, capture, '05-same-brain-dark');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('clean light theme card previews the complete question',
      (tester) async {
    narrowPhone(tester);
    final capture = GlobalKey();
    await tester.pumpWidget(harness(
      SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SameBrainCard(load: () async => fixture()),
        ),
      ),
      capture: capture,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play today'));
    await tester.pumpAndSettle();
    expect(find.text('Your pick'), findsOneWidget);
    expect(find.text('Guess their pick'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await screenshot(tester, capture, '06-same-brain-clean-light');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a disabled pilot leaves the existing app alone', (tester) async {
    narrowPhone(tester);
    final existing = Column(children: [
      PrivateInviteEntry(load: () async => const GrowthStatus(enabled: false)),
      SameBrainCard(load: () async => const GrowthStatus(enabled: false)),
      const Text('Existing Discover and games'),
    ]);
    await tester.pumpWidget(harness(existing));
    await tester.pumpAndSettle();
    expect(find.text('Private invite'), findsNothing);
    expect(find.text('Same Brain?'), findsNothing);
    expect(find.text('Existing Discover and games'), findsOneWidget);
  });

  testWidgets(
      'private invite creates a code and redemption waits for acceptance',
      (tester) async {
    narrowPhone(tester);
    final capture = GlobalKey();
    final sent = <String>[];
    await tester.pumpWidget(harness(
      PrivateInviteSheet(
        create: () async => 'ABCD2345',
        redeem: (code) async => sent.add(code),
      ),
      capture: capture,
    ));
    await tester.tap(find.text('Create my invite'));
    await tester.pumpAndSettle();
    expect(find.text('ABCD2345'), findsOneWidget);
    expect(find.text('Share invite'), findsOneWidget);
    await screenshot(tester, capture, '04-private-invite');
    await tester.tap(find.text('Send pair request'));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);
    expect(find.text('Enter the 8-character invite code or link.'),
        findsOneWidget);
    await tester.enterText(find.byType(TextField), 'abcd2345');
    await tester.tap(find.text('Send pair request'));
    await tester.pumpAndSettle();
    expect(sent, ['ABCD2345']);
    expect(
        find.textContaining('after the other person accepts'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
