import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/features/pair/pair_pill_preferences.dart';
import '../lib/features/pair/pair_pill_studio.dart';
import '../lib/features/pair/pair_surface.dart';
import '../lib/theme/pairzee_theme.dart';

void main() {
  test('recovers invalid and incomplete orders while retaining stable IDs', () {
    final result = PairPillPalette.fromJson({
      'actions': ['chat', 'watch', 'chat'],
      'activities': ['watch', 'draw'],
    });
    expect(result.actions, [PairPill.chat, PairPill.voice, PairPill.video]);
    expect(result.activities.map((pill) => pill.tab), [3, 2, 0]);
    final reordered = result.reorder(forActions: false, oldIndex: 0, newIndex: 3);
    expect(reordered.activities.map((pill) => pill.tab), [2, 0, 3]);
    expect(reordered.actions, result.actions);
  });

  test('theme changes persist separately and unsafe text uses readable ink', () async {
    SharedPreferences.setMockInitialValues({});
    const tint = PairPillTint(background: Colors.white, label: Color(0xffeeeeee));
    expect(tint.readableLabel(Colors.black), Colors.black);
    final dark = PairPillPalette.defaults.withTint(PairPill.watch, tint);
    final prefs = PairPillPreferences();
    expect(await prefs.save(PairPillSettings(dark: dark)), isTrue);
    final reopened = PairPillPreferences();
    await reopened.ensureLoaded();
    expect(reopened.current.dark.of(PairPill.watch).label, tint.label);
    expect(reopened.current.light.of(PairPill.watch).label, isNull);
  });

  testWidgets('reordered Watch pill still emits Watch ID', (tester) async {
    final hits = <int>[];
    await tester.pumpWidget(MaterialApp(
      theme: buildPairzeeTheme(Brightness.light),
      home: Scaffold(body: PairActivityTabs(selected: 0, onSelected: hits.add,
        palette: PairPillPalette.defaults.reorder(
          forActions: false, oldIndex: 2, newIndex: 0))),
    ));
    expect(tester.getCenter(find.text('Watch')).dx,
      lessThan(tester.getCenter(find.text('Games')).dx));
    await tester.tap(find.text('Watch'));
    expect(hits, [3]);
  });

  testWidgets('draft reorder does not persist on cancel and takes effect after save', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = PairPillPreferences();
    await tester.pumpWidget(MaterialApp(
      theme: buildPairzeeTheme(Brightness.light),
      home: Builder(builder: (context) => Scaffold(body: TextButton(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => PairPillStudio(preferences: preferences))),
        child: const Text('Open'),
      ))),
    ));
    Future<void> openAndReorder() async {
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final moving = find.byKey(const ValueKey('drag-chat'));
      final first = find.byKey(const ValueKey('drag-voice'));
      await tester.ensureVisible(moving);
      await tester.pumpAndSettle();
      final start = tester.getCenter(moving);
      final end = tester.getCenter(first) - const Offset(30, 0);
      final gesture = await tester.startGesture(start);
      await tester.pump();
      for (var step = 1; step <= 12; step++) {
        await gesture.moveTo(Offset.lerp(start, end, step / 12)!);
        await tester.pump(const Duration(milliseconds: 45));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.getCenter(moving).dx, lessThan(tester.getCenter(first).dx));
    }
    await openAndReorder();
    expect(preferences.current.light.actions.first, PairPill.voice);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(preferences.current.light.actions.first, PairPill.voice);
    await openAndReorder();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(preferences.current.light.actions.first, PairPill.chat);
  });
}
