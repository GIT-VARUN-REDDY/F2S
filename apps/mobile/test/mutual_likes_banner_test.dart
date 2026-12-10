import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/discover/mutual_likes_banner.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

const nila = (id: 'fixture-nila', name: 'Nila');
const title = 'You both liked each other';

Widget host({
  required Future<List<MutualLikeSuggestion>> Function() load,
  required Future<bool> Function(String) request,
  Stream<void>? hints,
}) =>
    MaterialApp(
      theme: buildPairzeeTheme(Brightness.light),
      home: Scaffold(
        body: MutualLikesBanner(
          load: load,
          requestPair: request,
          refreshHints: hints,
          refreshPeriod: const Duration(seconds: 1),
        ),
      ),
    );

void main() {
  testWidgets(
      'a reciprocal suggestion is hidden until returned; Pair now asks once',
      (tester) async {
    List<MutualLikeSuggestion> items = [];
    final approved = Completer<bool>();
    final ids = <String>[];
    await tester.pumpWidget(host(
      load: () async => items,
      request: (id) {
        ids.add(id);
        return approved.future;
      },
    ));
    await tester.pump();
    expect(find.text(title), findsNothing);
    items = [nila];
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text(title), findsOneWidget);
    expect(find.text('Nila'), findsOneWidget);
    await tester.tap(find.text('Pair now'));
    await tester.pump();
    await tester.tap(find.text('Pair now'), warnIfMissed: false);
    expect(ids, ['fixture-nila']);
    approved.complete(false);
    await tester.pump();
    expect(find.text(title), findsNothing);
    expect(find.text('Pair request sent to Nila.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(title), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a suggestion disappears on refresh and does not auto-pair',
      (tester) async {
    List<MutualLikeSuggestion> items = [nila];
    var calls = 0;
    await tester.pumpWidget(host(
      load: () async => items,
      request: (_) async {
        calls++;
        return false;
      },
    ));
    await tester.pump();
    expect(find.text(title), findsOneWidget);
    items = [];
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text(title), findsNothing);
    expect(calls, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('coalesces multiple in-app hints into one fresh read',
      (tester) async {
    final hints = StreamController<void>.broadcast();
    var loads = 0;
    await tester.pumpWidget(host(
      hints: hints.stream,
      load: () async {
        loads++;
        return loads > 1 ? [nila] : [];
      },
      request: (_) async => false,
    ));
    await tester.pump();
    expect(loads, 1);
    hints.add(null);
    hints.add(null);
    await tester.pump();
    expect(loads, 1);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(loads, 2);
    expect(find.text(title), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await hints.close();
  });
}
