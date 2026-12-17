import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('shared actions have no shadows in ${brightness.name}',
        (tester) async {
      final theme = buildPairzeeTheme(brightness);
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PairzeeChip(label: 'Selected', selected: true, onTap: () {}),
              PairzeeChip(label: 'Unselected', selected: false, onTap: () {}),
              PairzeeGradientButton(label: 'Continue', onPressed: () {}),
              PairzeeAccentIconButton(
                icon: const Icon(Icons.add),
                onPressed: () {},
                tooltip: 'Add',
              ),
            ],
          ),
        ),
      ));

      for (final type in [PairzeeChip, PairzeeGradientButton]) {
        final withinControl = find.descendant(
          of: find.byType(type),
          matching: find.byWidgetPredicate((widget) {
            final decoration = switch (widget) {
              Container() => widget.decoration,
              AnimatedContainer() => widget.decoration,
              _ => null,
            };
            return decoration is BoxDecoration &&
                (decoration.boxShadow?.isNotEmpty ?? false);
          }),
        );
        expect(withinControl, findsNothing);
      }
      expect(theme.chipTheme.elevation, 0);
      expect(theme.chipTheme.pressElevation, 0);
      expect(theme.iconButtonTheme.style!.elevation!.resolve({}), 0);
      expect(theme.iconButtonTheme.style!.shadowColor!.resolve({}),
          Colors.transparent);
      expect(find.byTooltip('Add'), findsOneWidget);
    });
  }
}
