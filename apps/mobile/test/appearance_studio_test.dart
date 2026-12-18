import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/profile/appearance_studio.dart';
import 'package:pairzee/theme/appearance_colors.dart';

void main() {
  testWidgets('hex edits preview before saving only the selected mode', (
    tester,
  ) async {
    final saved = <PairzeeAppearance>[];
    await _open(tester, (appearance) async {
      saved.add(appearance);
      return true;
    });

    await _edit(tester, 'sentBubble');
    await tester.enterText(
      find.byKey(const ValueKey('appearance-hex')),
      '#112233',
    );
    await tester.pumpAndSettle();
    final bubble = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('appearance-preview-bubble-Sent')),
    );
    final decoration = bubble.decoration as BoxDecoration;
    expect(decoration.color, const Color(0xff112233));
    expect(decoration.gradient, isNull);
    expect(saved, isEmpty);

    await tester.tap(find.text('Use color'));
    await tester.pumpAndSettle();
    expect(saved, isEmpty);

    await tester.tap(find.text('Save appearance'));
    await tester.pumpAndSettle();
    expect(saved, hasLength(1));
    expect(
      saved.single.forBrightness(Brightness.light).sentBubble,
      const Color(0xff112233),
    );
    expect(saved.single.forBrightness(Brightness.dark).sentBubble, isNull);
    expect(find.text('Open Appearance'), findsOneWidget);
  });

  testWidgets('cancelling a color or the studio leaves storage untouched', (
    tester,
  ) async {
    var saves = 0;
    await _open(tester, (_) async {
      saves++;
      return true;
    });
    await _edit(tester, 'background');
    await tester.enterText(
      find.byKey(const ValueKey('appearance-hex')),
      '#XYZ',
    );
    await tester.pumpAndSettle();
    final use = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Use color'),
    );
    expect(use.onPressed, isNull);
    expect(find.text('Enter a valid hex color.'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(saves, 0);
    expect(find.text('Open Appearance'), findsOneWidget);
  });
}

Future<void> _open(
  WidgetTester tester,
  Future<bool> Function(PairzeeAppearance) onSave,
) async {
  await tester.pumpWidget(
    const MaterialApp(home: Scaffold(body: SizedBox())),
  );
  final context = tester.element(find.byType(Scaffold));
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('Open Appearance')),
    ),
  );
  await tester.pumpAndSettle();
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => AppearanceStudio(
        initial: const PairzeeAppearance(),
        initialBrightness: Brightness.light,
        onSave: onSave,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _edit(WidgetTester tester, String field) async {
  final row = find.byKey(ValueKey('appearance-field-$field'));
  await tester.scrollUntilVisible(
    row,
    210,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(row);
  await Scrollable.ensureVisible(tester.element(row), alignment: 0.2);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('appearance-hex')), findsOneWidget);
}
