import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/pair/pair_surface.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

void main() {
  testWidgets('dark cards, loaders, presence and PairSpace scenes are flat', (
    tester,
  ) async {
    final theme = buildPairzeeTheme(Brightness.dark);
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      home: const Scaffold(
        body: Column(
          children: [
            LiquidGlassCard(child: Text('Standard')),
            LiquidGlassCard(strong: true, solid: true, child: Text('Strong')),
            PairFocalGlass(
              scene: PairGlassScene.identity,
              child: Text('Identity'),
            ),
            PairzeeDotLoader(),
            AvatarBadge(name: 'Pairzee', showPresence: true, isOnline: true),
          ],
        ),
      ),
    ));
    expect(find.text('Identity'), findsOneWidget);
    expect(theme.shadowColor, Colors.transparent);
    expect(theme.colorScheme.shadow, Colors.transparent);
    expect(theme.popupMenuTheme.elevation, 0);
    expect(theme.popupMenuTheme.shadowColor, Colors.transparent);
    expect(
      find.byWidgetPredicate((widget) {
        final decoration = switch (widget) {
          Container() => widget.decoration,
          DecoratedBox() => widget.decoration,
          _ => null,
        };
        return decoration is BoxDecoration &&
            (decoration.boxShadow?.isNotEmpty ?? false);
      }),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });
}
