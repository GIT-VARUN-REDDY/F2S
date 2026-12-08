import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/pair/chat_sheet.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

ChatMessageDto message(String kind, {String text = ''}) =>
    ChatMessageDto.fromJson({
      'id': 'original',
      'pairId': 'pair',
      'kind': kind,
      'text': text,
      'createdAt': '2026-12-01T12:00:00.000Z',
    });

Widget panel(Widget child) => MaterialApp(
      theme: buildPairzeeTheme(Brightness.light),
      home: Scaffold(body: Center(child: SizedBox(width: 220, child: child))),
    );

void main() {
  test('reads pointer-only and compatible legacy reply references', () {
    ChatMessageDto decode(Map<String, dynamic> ref) => ChatMessageDto.fromJson({
          'id': 'reply',
          'pairId': 'pair',
          'kind': 'text',
          'text': 'Reply',
          'createdAt': '2026-12-01T12:01:00.000Z',
          ...ref,
        });

    expect(decode({'replyToId': 'original'}).quotedMessageId, 'original');
    expect(
      decode({'replyTo': {'id': 'legacy', 'text': 'Old snapshot'}})
          .quotedMessageId,
      'legacy',
    );
    expect(decode({'replyTo': {'id': 7}}).quotedMessageId, isNull);
    expect(decode({}).quotedMessageId, isNull);
  });

  testWidgets('quote shows original text and offers the exact jump action',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(panel(ChatQuotePreview(
      original: message('text', text: 'Current version of the original'),
      mine: false,
      onJump: () => taps++,
    )));
    await tester.tap(find.text('Current version of the original'));
    expect(taps, 1);

    await tester.pumpWidget(panel(ChatQuotePreview(
      original: null,
      mine: false,
      onJump: () => taps++,
    )));
    expect(find.text('Current version of the original'), findsNothing);
    await tester.tap(find.text('Original message unavailable'));
    expect(taps, 1);
  });

  testWidgets('media quote does not render a URL or nested player',
      (tester) async {
    for (final (kind, label) in [('image', 'Photo'), ('voice', 'Voice note')]) {
      await tester.pumpWidget(panel(ChatQuotePreview(
        original: message(kind, text: 'https://private.example/media'),
        mine: true,
      )));
      expect(find.text(label), findsOneWidget);
      expect(find.textContaining('https://'), findsNothing);
      expect(find.byType(Image), findsNothing);
    }
  });

  testWidgets('chat load error is actionable and explains retained cache',
      (tester) async {
    var retries = 0;
    for (final cached in [false, true]) {
      await tester.pumpWidget(panel(ChatHistoryUnavailable(
        hasCachedMessages: cached,
        onRetry: () => retries++,
      )));
      expect(find.text(cached
          ? 'Chat couldn’t refresh. Showing saved messages.'
          : 'Couldn’t load chat.'), findsOneWidget);
      expect(find.textContaining('Break the ice'), findsNothing);
      await tester.tap(find.text('Retry loading chat'));
    }
    expect(retries, 2);
  });
}
