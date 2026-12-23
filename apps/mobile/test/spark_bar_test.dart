import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/pair/spark_bar.dart';
import 'package:pairzee/theme/pairzee_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('spark validation accepts only bounded emoji sequences', () {
    for (final value in ['❤️', '🫶🏻', '👩🏽‍💻', '🇮🇳', '7️⃣', '🏳️‍🌈', '🐼']) {
      expect(SparkPreferences.parse(value), value, reason: value);
    }
    for (final value in ['word', 'a❤️', '😂🔥', '7', '🏻', '🔥🏻', '🇮',
      '👩‍', '🐼\n', '<b>', ' 🐼 ', null]) {
      expect(SparkPreferences.parse(value), isNull, reason: '$value');
    }
    expect(SparkPreferences.shortcuts(['❤', '❤️', '🐼', '🐼', 'x',
      '💜', '🌙', '🌻', '✨', '🏳️‍🌈', '🍇']),
        ['🐼', '💜', '🌙', '🌻', '✨', '🏳️‍🌈']);
  });

  test('custom shortcuts are scoped to a signed-in user', () async {
    expect(await SparkPreferences.save('one', ['🐼', '🐼', 'no']), isTrue);
    expect(await SparkPreferences.load('one'), ['🐼']);
    expect(await SparkPreferences.load('two'), isEmpty);
  });

  testWidgets('edit, add, save and send a custom spark without removing defaults',
      (tester) async {
    final sent = <String>[];
    Widget app(String userId) => MaterialApp(
      theme: buildPairzeeTheme(Brightness.dark),
      home: Scaffold(body: PairzeeSparkBar(userId: userId, onSend: sent.add)),
    );

    await tester.pumpWidget(app('one'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Send ❤️'), findsOneWidget);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('custom-spark-input'));
    await tester.enterText(input, 'not text');
    await tester.tap(find.byTooltip('Add spark'));
    await tester.pump();
    expect(find.text('Enter one emoji.'), findsOneWidget);
    await tester.enterText(input, '🐼');
    await tester.tap(find.byTooltip('Add spark'));
    await tester.pumpAndSettle();
    final save = find.text('Save sparks');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Send 🐼'));
    expect(sent, ['🐼']);
    expect(find.byTooltip('Send ❤️'), findsOneWidget);
    await tester.pumpWidget(app('two'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Send 🐼'), findsNothing);
    await tester.pumpWidget(app('one'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Send 🐼'), findsOneWidget);
  });
  testWidgets('tap sends once; hold repeats below four per second and tracks finger',
      (tester) async {
    final sent = <String>[];
    final holding = <bool>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(child: PairzeeSparkBar(
        userId: 'one', onSend: sent.add, onHoldChanged: holding.add,
      ))),
    ));
    await tester.pumpAndSettle();
    final heart = find.byKey(const ValueKey('spark-send-❤️'));
    await tester.tap(heart);
    await tester.pump();
    expect(sent, ['❤️']);
    sent.clear();

    final gesture = await tester.startGesture(tester.getCenter(heart));
    await tester.pump(const Duration(milliseconds: 600));
    expect(sent, ['❤️']);
    final follower = find.byKey(const ValueKey('spark-follow-finger'));
    expect(follower, findsOneWidget);
    final first = tester.getCenter(follower);
    await gesture.moveBy(const Offset(92, -76));
    await tester.pump(const Duration(milliseconds: 100));
    final moved = tester.getCenter(follower) - first;
    // Evenly divided spark cells may begin at a fractional logical pixel.
    // The finger follower must still track both axes to within a hundredth.
    expect(moved.dx, closeTo(92, .01));
    expect(moved.dy, closeTo(-76, .01));
    final followerText = tester.widget<Text>(find.descendant(
      of: follower, matching: find.byType(Text)));
    expect(followerText.style?.inherit, isFalse);
    expect(followerText.style?.decoration, TextDecoration.none);
    expect(find.byWidgetPredicate((w) =>
      w.key is ValueKey<String> &&
      (w.key as ValueKey<String>).value.startsWith('spark-particle-')).evaluate().length,
        greaterThan(2));
    await tester.pump(const Duration(milliseconds: 900));
    expect(sent.length, inInclusiveRange(3, 5));
    expect(sent.every((e) => e == '❤️'), isTrue);
    await gesture.up();
    await tester.pump();
    final stopped = sent.length;
    await tester.pump(const Duration(seconds: 2));
    expect(sent.length, stopped);
    expect(follower, findsNothing);
    expect(holding, [true, false]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancelled or account-switched hold stops immediately', (tester) async {
    final sent = <String>[];
    Widget app(String account) => MaterialApp(home: Scaffold(
      body: Center(child: PairzeeSparkBar(userId: account, onSend: sent.add)),
    ));
    await tester.pumpWidget(app('one'));
    await tester.pumpAndSettle();
    final heart = find.byKey(const ValueKey('spark-send-❤️'));
    final first = await tester.startGesture(tester.getCenter(heart));
    await tester.pump(const Duration(milliseconds: 600));
    await first.cancel();
    await tester.pump(const Duration(seconds: 1));
    expect(sent, ['❤️']);
    final next = await tester.startGesture(tester.getCenter(heart));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpWidget(app('two'));
    await tester.pump(const Duration(seconds: 1));
    await next.up();
    expect(sent, ['❤️', '❤️']);
    expect(find.byKey(const ValueKey('spark-follow-finger')), findsNothing);
    expect(tester.takeException(), isNull);
  });

}
