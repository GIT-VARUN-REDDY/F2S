import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/core/push_intent.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  UserMe own(String id) =>
      UserMe.fromJson({'id': id, 'pairId': 'pair-1', 'onboarded': true});
  final pair = PairDto.fromJson({
    'id': 'pair-1',
    'partner': {'id': 'partner'},
  }, 'me');

  test(
    'only local known paths are accepted and expired invites cannot route',
    () {
      expect(
        PushIntent.parse('https://example.com/pair', {'type': 'chat'}),
        isNull,
      );
      expect(PushIntent.parse('/pair-other', {'type': 'chat'}), isNull);
      expect(PushIntent.parse('/pair', {'expiresAt': 'invalid'}), isNull);
      final push = PushIntent.parse('/pair', {
        'type': 'game_invite',
        'expiresAt': '1000',
        'recipientId': 'me',
        'pairId': 'pair-1',
      })!;
      expect(push.destination, PushDestination.games);
      expect(push.expired(DateTime.fromMillisecondsSinceEpoch(1000)), isTrue);
      expect(push.matchesAccount('different'), isFalse);
      expect(push.matchesPair('different'), isFalse);
    },
  );

  test('retired game invites cannot open Games', () {
    const data = {'type': 'game_invite', 'game': 'pong', 'inviteId': 'old'};
    expect(PushIntent.parse('/pair/games', data), isNull);
    expect(
      PushIntent.parse('/pair/games', {...data, 'game': 'chess'})?.destination,
      PushDestination.games,
    );
  });

  test(
    'cold-start chat tap survives until matching pair restores and opens once',
    () async {
      final app = AppState(loadCurrentPair: (_) async => pair);
      addTearDown(app.dispose);
      app.handleNotificationRoute('/pair', {
        'type': 'chat',
        'recipientId': 'me',
        'pairId': 'pair-1',
      });
      expect(app.pushChatRequested, isFalse);
      app.booted = true;
      app.user = own('me');
      await app.loadPair();
      expect(app.activeTab, 1);
      expect(app.takePushChatRequest(), isTrue);
      expect(app.takePushChatRequest(), isFalse);
    },
  );

  test(
    'game taps open live Games; other account and expired taps cannot navigate',
    () {
      final app = AppState()
        ..booted = true
        ..user = own('me')
        ..pair = pair
        ..pairSubTab = 3;
      addTearDown(app.dispose);
      app.handleNotificationRoute('/pair', {
        'type': 'game_invite',
        'recipientId': 'other',
        'pairId': 'pair-1',
      });
      app.handleNotificationRoute('/pair', {
        'type': 'game_invite',
        'recipientId': 'me',
        'pairId': 'pair-1',
        'expiresAt': '1000',
      });
      expect(app.activeTab, 0);
      expect(app.pairSubTab, 3);
      app.handleNotificationRoute('/pair', {
        'type': 'game_invite',
        'recipientId': 'me',
        'pairId': 'pair-1',
      });
      expect(app.activeTab, 1);
      expect(app.pairSubTab, 0);
      expect(app.pushChatRequested, isFalse);
    },
  );

  test(
    'legacy pairing push focuses its actual request without stacking the inbox',
    () {
      final app =
          AppState(loadCurrentNotifications: () async => (items: <NotificationDto>[], unread: 0))
            ..booted = true
            ..user = own('me');
      addTearDown(app.dispose);
      const payload = {
        'type': 'pair_request',
        'requestId': 'target',
        'recipientId': 'me',
      };
      app.handleNotificationRoute('/discover', payload);
      expect(app.focusedPairRequestId, 'target');
      expect(app.takePushNotificationsRequest(), isTrue);
      app.notificationsSheetOpen = true;
      for (var i = 0; i < 4; i++) {
        app.handleNotificationRoute('/discover', payload);
      }
      expect(app.focusedPairRequestId, 'target');
      expect(app.takePushNotificationsRequest(), isFalse);
    },
  );

  test('a game notification only matches its exact active incoming invite', () {
    final app = AppState()
      ..booted = true
      ..user = own('me')
      ..pair = pair;
    addTearDown(app.dispose);
    app.handleNotificationRoute('/pair/games', {
      'type': 'game_invite',
      'inviteId': 'invite-a',
      'pairId': 'pair-1',
    });
    expect(app.activeTab, 1);
    expect(app.pairSubTab, 0);
    expect(app.focusedGameInviteId, 'invite-a');
    expect(
      PushIntent.isActiveGameInvite('invite-a', {
        'inviteId': 'invite-a',
        'by': 'partner',
        'game': 'chess',
      }, 'me'),
      isTrue,
    );
    expect(
      PushIntent.isActiveGameInvite('invite-a', {
        'inviteId': 'invite-b',
        'by': 'partner',
        'game': 'chess',
      }, 'me'),
      isFalse,
    );
    expect(PushIntent.isActiveGameInvite('invite-a', null, 'me'), isFalse);
    expect(
      PushIntent.isActiveGameInvite('invite-a', {
        'inviteId': 'invite-a',
        'by': 'me',
      }, 'me'),
      isFalse,
    );
  });

  test('general notification opens the in-app inbox once', () {
    final app = AppState()
      ..booted = true
      ..user = own('me');
    addTearDown(app.dispose);
    app.handleNotificationRoute('/notifications', {'recipientId': 'me'});
    expect(app.takePushNotificationsRequest(), isTrue);
    expect(app.takePushNotificationsRequest(), isFalse);
  });
}
