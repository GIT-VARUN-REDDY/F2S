import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/pair/chat_typing_indicator.dart';

void main() {
  testWidgets('typing sends once per burst and stops when idle or cleared', (
    tester,
  ) async {
    final outgoing = <bool>[];
    final typing = ChatTypingActivity(
      send: outgoing.add,
      onPartnerChanged: (_) {},
    );
    typing.textChanged('h');
    typing.textChanged('hi');
    expect(outgoing, [true]);
    await tester.pump(const Duration(seconds: 2));
    expect(outgoing, [true, false]);
    typing.textChanged('hello');
    typing.textChanged('  ');
    typing.dispose();
    expect(outgoing, [true, false, true, false]);
  });

  testWidgets('remote typing clears on explicit stop, reset or missing stop', (
    tester,
  ) async {
    final partner = <bool>[];
    final typing = ChatTypingActivity(
      send: (_) {},
      onPartnerChanged: partner.add,
    );
    typing.receive(true);
    await tester.pump(const Duration(seconds: 3));
    typing.receive(true);
    await tester.pump(const Duration(seconds: 3));
    expect(partner, [true]);
    await tester.pump(const Duration(seconds: 1));
    expect(partner, [true, false]);
    typing.receive(true);
    typing.reset();
    typing.dispose();
    expect(partner, [true, false, true, false]);
  });

  testWidgets(
    'typing dots have a stable accessible label and honor reduced motion',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: Scaffold(body: ChatTypingIndicator(color: Colors.black)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Typing'), findsOneWidget);
      expect(find.bySemanticsLabel('Partner is typing'), findsOneWidget);
    },
  );
}
