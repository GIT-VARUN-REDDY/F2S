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
}
