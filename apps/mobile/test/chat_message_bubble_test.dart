import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/pair/chat_sheet.dart';
import 'package:pairzee/theme/appearance_colors.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

void main() {
  testWidgets('chat uses separate custom colors and defaults unreadable ink safely',
      (tester) async {
    const incomingFill = Color(0xFFFAF8FE);
    const outgoingFill = Color(0xFF020103);
    const incomingText = Color(0xFF54167E);
    final base = buildPairzeeTheme(Brightness.light);
    final theme = base.copyWith(extensions: [
      ...base.extensions.values,
      const AppearancePalette(
        sentBubble: outgoingFill,
        receivedBubble: incomingFill,
        receivedText: incomingText,
      ),
    ]);
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      home: const Scaffold(
        body: Column(
          children: [
            ChatMessageBubble(mine: true, child: Text('Outgoing')),
            ChatMessageBubble(
              mine: false,
              child: ChatQuotePreview(original: null, mine: false),
            ),
          ],
        ),
      ),
    ));

    final bubbles = find.byType(ChatMessageBubble);
    final sent = ChatBubbleAppearance.resolve(
      tester.element(bubbles.first),
      mine: true,
    );
    final received = ChatBubbleAppearance.resolve(
      tester.element(bubbles.last),
      mine: false,
    );
    expect(sent.fill, outgoingFill);
    expect(sent.gradient, isNull);
    expect(sent.text, Colors.white);
    expect(received.fill, incomingFill);
    expect(received.text, incomingText);
    expect(received.metaText, incomingText);
    expect(DefaultTextStyle.of(tester.element(find.text('Outgoing'))).style.color,
        Colors.white);
    expect(
      tester.widget<Text>(find.text('Original message unavailable')).style?.color,
      incomingText,
    );
  });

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
