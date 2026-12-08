import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/pair/chat_sheet.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('received chat has a visible readable bubble in ${brightness.name}',
        (tester) async {
      final colors = brightness == Brightness.dark
          ? PairzeeColors.dark
          : PairzeeColors.light;
      const incoming = ValueKey('incoming');
      const outgoing = ValueKey('outgoing');
      await tester.pumpWidget(MaterialApp(
        theme: buildPairzeeTheme(brightness),
        home: Scaffold(
          backgroundColor: colors.glassSolid,
          body: Column(
            children: const [
              ChatMessageBubble(
                key: incoming,
                mine: false,
                child: Text('Message from my pair'),
              ),
              ChatMessageBubble(
                key: outgoing,
                mine: true,
                child: Text('My reply'),
              ),
            ],
          ),
        ),
      ));

      BoxDecoration decoration(Key key) => tester
          .widget<DecoratedBox>(find.descendant(
            of: find.byKey(key),
            matching: find.byType(DecoratedBox),
          ))
          .decoration as BoxDecoration;
      final received = decoration(incoming);
      final fill = received.color!;
      expect(fill.a, 1);
      expect(fill, isNot(Color.alphaBlend(colors.glass2, colors.glassSolid)));
      expect(received.border, Border.all(color: colors.edgeStrong));
      final ink = colors.ink.computeLuminance();
      final bg = fill.computeLuminance();
      final contrast = ink > bg ? (ink + .05) / (bg + .05) : (bg + .05) / (ink + .05);
      expect(contrast, greaterThan(4.5));
      expect(decoration(outgoing).gradient, colors.brandGrad);
      expect(find.text('Message from my pair'), findsOneWidget);
      expect(find.text('My reply'), findsOneWidget);
    });
  }
}
