import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';

void main() {
  test('unread badge tracks new partner messages only until chat opens', () {
    final state = AppState();
    state.user = UserMe.fromJson({'id': 'me', 'name': 'Test', 'pairId': 'p'});
    ChatMessageDto message(String id,
            {String pairId = 'p', String senderId = 'partner'}) =>
        ChatMessageDto.fromJson({
          'id': id,
          'pairId': pairId,
          'senderId': senderId,
          'kind': 'text',
          'text': 'Test',
          'createdAt': DateTime.now().toUtc().toIso8601String(),
        });

    state.receiveChatMessage(message('ours', senderId: 'me'));
    state.receiveChatMessage(message('other-pair', pairId: 'q'));
    expect(state.unreadChat, 0);
    state.receiveChatMessage(message('first'));
    state.receiveChatMessage(message('first'));
    expect(state.unreadChat, 1);
    state.setChatOpen(true);
    state.receiveChatMessage(message('second'));
    expect(state.unreadChat, 0);
    state.setChatOpen(false);
    state.receiveChatMessage(message('second'));
    state.receiveChatMessage(message('third'));
    expect(state.unreadChat, 1);
    state.user = UserMe.fromJson({'id': 'next', 'name': 'Test', 'pairId': 'q'});
    state.receiveChatMessage(message('old'));
    expect(state.unreadChat, 0);
    expect(state.recentChat, isEmpty);
    state.dispose();
  });
}
