import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/pair/chat_message_row.dart';

const older = '693572000000000000000001';
const anchor = '693572000000000000000002';
const newer = '693572000000000000000003';
const their = '693572000000000000000004';
const now = '2026-12-08T12:44:00.000Z';

ChatMessageDto message(String id, {
  String sender = 'me',
  String pair = 'pair',
  String? readAt,
}) => ChatMessageDto(
  id: id, senderId: sender, pairId: pair, readAt: readAt,
  kind: 'text', text: 'A chat message', createdAt: DateTime.now().toUtc().toIso8601String(),
);

void main() {
  test('only a genuine current-partner read receipt advances outgoing Seen', () {
    final state = AppState();
    addTearDown(state.dispose);
    state.user = UserMe.fromJson({'id': 'me', 'name': 'Test', 'pairId': 'pair'});
    state.pair = PairDto.fromJson({'id': 'pair', 'partner': {'id': 'other'}}, 'me');
    for (final row in [message(older), message(anchor), message(newer), message(their, sender: 'other')]) {
      state.rememberChat(row);
    }
    Map<String, dynamic> receipt({
      String id = anchor,
      String sender = 'other',
      String pair = 'pair',
    }) => {'userId': sender, 'pairId': pair, 'upTo': id, 'at': now};

    expect(state.isChatMessageSeen(message(older)), isFalse);
    expect(state.applyChatReadReceipt(receipt(sender: 'me')), isFalse);
    expect(state.applyChatReadReceipt(receipt(pair: 'old-pair')), isFalse);
    expect(state.applyChatReadReceipt(receipt(id: their)), isFalse);
    expect(state.applyChatReadReceipt(receipt(id: 'ffffffffffffffffffffffff')), isFalse);
    expect(state.applyChatReadReceipt(receipt()), isTrue);
    expect(state.applyChatReadReceipt(receipt(id: older)), isFalse);
    expect(state.isChatMessageSeen(message(older)), isTrue);
    expect(state.isChatMessageSeen(message(anchor)), isTrue);
    expect(state.isChatMessageSeen(message(newer)), isFalse);
    expect(state.isChatMessageSeen(message(newer, readAt: now)), isTrue);
    expect(state.isChatMessageSeen(message(their, sender: 'other', readAt: now)), isFalse);
    state.user = UserMe.fromJson({'id': 'me', 'name': 'Test', 'pairId': 'another'});
    expect(state.isChatMessageSeen(message(older, pair: 'another')), isFalse);
  });

  test('authoritative reactions are idempotent and retain legacy toggle', () {
    const toggled = {'userId': 'other', 'emoji': '👍'};
    final first = AppState.chatReactionsAfter(const {}, toggled)!;
    expect(first, {'other': '👍'});
    expect(AppState.chatReactionsAfter(first, toggled), isEmpty);
    final confirmed = {...toggled, 'reaction': '👍'};
    expect(AppState.chatReactionsAfter(first, confirmed), first);
    expect(AppState.chatReactionsAfter(first, {...confirmed, 'reaction': null}), isEmpty);
  });

  test('parses shared reaction buckets as user-to-emoji', () {
    final row = ChatMessageDto.fromJson({
      'reactions': {
        '👍': ['other', 1, ''],
        'legacy-user': '😂',
        '🎉': ['me'],
      },
    });
    expect(row.reactions, {'other': '👍', 'legacy-user': '😂', 'me': '🎉'});
  });

  testWidgets('deliberate horizontal swipe replies, long-press remains separate',
      (tester) async {
    var replies = 0;
    var holds = 0;
    await tester.pumpWidget(MaterialApp(
      home: Material(
        child: Center(
          child: ChatMessageGestures(
            onReply: () => replies++,
            onLongPress: () => holds++,
            child: const SizedBox(width: 200, height: 50, child: Center(child: Text('hello'))),
          ),
        ),
      ),
    ));
    final bubble = find.byType(ChatMessageGestures);
    await tester.drag(bubble, const Offset(24, 0));
    await tester.drag(bubble, const Offset(-85, 0));
    await tester.drag(bubble, const Offset(0, 78));
    expect(replies, 0);
    await tester.drag(bubble, const Offset(90, 0));
    expect(replies, 1);
    expect(holds, 0);
    await tester.longPress(bubble);
    expect(holds, 1);
    expect(replies, 1);
  });

  testWidgets('metadata uses device-local time and no incoming delivery label',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Material(
        child: Column(
          children: [
            ChatMessageMeta(key: ValueKey('sent'), createdAt: now, mine: true, seen: false, color: Colors.black),
            ChatMessageMeta(key: ValueKey('seen'), createdAt: now, mine: true, seen: true, color: Colors.black),
            ChatMessageMeta(key: ValueKey('incoming'), createdAt: now, mine: false, seen: false, color: Colors.black),
          ],
        ),
      ),
    ));
    final incoming = find.byKey(const ValueKey('incoming'));
    final context = tester.element(incoming);
    final expected = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(DateTime.parse(now).toLocal()),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    expect(find.text(expected), findsNWidgets(3));
    expect(find.text('Sent'), findsOneWidget);
    expect(find.text('Seen'), findsOneWidget);
    expect(find.descendant(of: incoming, matching: find.text('Sent')), findsNothing);
  });
}
