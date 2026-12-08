import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/push_service.dart';

void main() {
  test('foreground received chat uses private visibility and existing channel', () {
    final details = PushService.androidDetailsFor('messages');
    expect(details.channelId, 'messages');
    expect(details.visibility, NotificationVisibility.private);
    expect(details.importance, Importance.high);
  });

  test('other notification channels and fallback continue unchanged', () {
    final games = PushService.androidDetailsFor('games');
    expect(games.channelId, 'games');
    expect(games.visibility, isNull);
    expect(PushService.androidDetailsFor('unknown').channelId, 'general');
  });
}
