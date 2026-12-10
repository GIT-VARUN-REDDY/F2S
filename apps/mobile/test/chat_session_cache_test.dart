import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';

void main() {
  test('chat cache is bounded by the current pair and account', () {
    final state = AppState();
    UserMe account(String id, String? pair) =>
        UserMe.fromJson({'id': id, 'name': 'Test', 'pairId': pair});
    ChatMessageDto entry(String id, String pair) => ChatMessageDto.fromJson({
          'id': id,
          'pairId': pair,
          'senderId': 'sender',
          'kind': 'text',
          'text': 'Test',
          'createdAt': DateTime.now().toUtc().toIso8601String(),
        });

    state.user = account('a', 'pair-a');
    state.rememberChat(entry('first', 'pair-a'));
    state.rememberChat(entry('wrong', 'pair-b'));
    expect(state.recentChat.map((m) => m.id), ['first']);
    state.rememberChat(entry('first', 'pair-a'));
    expect(state.recentChat, hasLength(1));

    for (var n = 0; n < 201; n++) {
      state
          .rememberChat(entry('msg-${n.toString().padLeft(3, '0')}', 'pair-a'));
    }
    expect(state.recentChat, hasLength(200));
    state.forgetChat('msg-100');
    expect(state.recentChat.map((m) => m.id), isNot(contains('msg-100')));

    state.user = account('b', 'pair-a');
    expect(state.recentChat, isEmpty);
    state.rememberChat(entry('another', 'pair-a'));
    state.user = account('b', null);
    expect(state.recentChat, isEmpty);
  });
}
