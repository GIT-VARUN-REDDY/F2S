import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('glass controls are borderless in ${brightness.name}',
        (tester) async {
      final theme = buildPairzeeTheme(brightness);
      expect(theme.chipTheme.side, BorderSide.none);
      expect(
          theme.outlinedButtonTheme.style?.side?.resolve({}), BorderSide.none);
      expect(theme.iconButtonTheme.style?.side?.resolve({}), BorderSide.none);
      expect(
          theme.switchTheme.trackOutlineColor?.resolve({}), Colors.transparent);
      expect(theme.inputDecorationTheme.focusedBorder?.borderSide.width,
          greaterThan(0));
      var taps = 0;
      final chip = find.byKey(const Key('glass-chip'));
      final button = find.byKey(const Key('glass-button'));
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(
            body: Column(children: [
          PairzeeChip(
              key: const Key('glass-chip'),
              label: 'Games',
              selected: true,
              onTap: () => taps++),
          PairzeeGradientButton(
              key: const Key('glass-button'),
              label: 'Invite',
              onPressed: () => taps++),
        ])),
      ));
      final decoration = tester
          .widget<AnimatedContainer>(
            find
                .descendant(of: chip, matching: find.byType(AnimatedContainer))
                .first,
          )
          .decoration as BoxDecoration;
      expect(decoration.border, isNull);
      expect(decoration.gradient, isNotNull);
      for (final widget in tester.widgetList<Container>(
          find.descendant(of: button, matching: find.byType(Container)))) {
        if (widget.decoration case final BoxDecoration deco) {
          expect(deco.border, isNull);
        }
      }
      await tester.tap(find.text('Games'));
      await tester.tap(find.text('Invite'));
      expect(taps, 2);
      await tester.pumpAndSettle();
    });
  }
}
