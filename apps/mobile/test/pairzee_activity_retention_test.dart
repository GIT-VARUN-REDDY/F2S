import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/activity_retention.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';

void main() {
  test('retention is 24 elapsed hours inclusive, not a calendar day', () {
    final clock = DateTime.utc(2026, 12, 10, 11);
    expect(isExpiredPairzeeActivity('2026-12-09T16:30:00+05:30', now: clock),
        isTrue);
    expect(isExpiredPairzeeActivity('2026-12-09T11:00:00.001Z', now: clock),
        isFalse);
  });

  test('cached chat and inbox expire without removing current items or pair',
      () {
    final app = AppState();
    app.user = UserMe.fromJson({'id': 'self', 'pairId': 'pair'});
    final now = DateTime.now().toUtc();
    final old = now.subtract(const Duration(hours: 23, minutes: 59));
    final future = now.add(const Duration(minutes: 2));
    ChatMessageDto message(String id, DateTime time) =>
        ChatMessageDto.fromJson({
          'id': id,
          'pairId': 'pair',
          'senderId': 'other',
          'createdAt': time.toIso8601String(),
          'text': id,
        });
    NotificationDto notice(String id, DateTime time) =>
        NotificationDto.fromJson({
          'id': id,
          'createdAt': time.toIso8601String(),
        });
    app.receiveChatMessage(message('old', old));
    app.receiveChatMessage(message('new', now));
    app.notifications = [notice('old', old), notice('new', now)];
    app.unreadNotifs = 2;
    app.pruneExpiredActivity(now: future);
    expect(app.recentChat.map((m) => m.id), ['new']);
    expect(app.notifications.map((n) => n.id), ['new']);
    expect(app.unreadChat, 1);
    expect(app.unreadNotifs, 1);
    expect(app.user?.pairId, 'pair');
    app.receiveChatMessage(
        message('stale-delivery', now.subtract(const Duration(hours: 25))));
    expect(app.recentChat.map((m) => m.id), ['new']);
    expect(app.unreadChat, 1);
  });
}
