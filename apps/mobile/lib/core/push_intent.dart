enum PushDestination { discover, pair, chat, games, profile, notifications, freeTogether }

/// Navigation hint only; never substitutes for the application's authorized
/// reads or accepts an invite/call based on an untrusted push payload.
class PushIntent {
  const PushIntent._(
    this.destination,
    this.recipientId,
    this.pairId,
    this.expiresAt,
    this.requestId,
    this.gameInviteId,
  );

  final PushDestination destination;
  final String? recipientId;
  final String? pairId;
  final DateTime? expiresAt;
  final String? requestId;
  final String? gameInviteId;

  static PushIntent? parse(String url, Map<String, dynamic> data) {
    if (data['type'] == 'game_invite' && data['game'] == 'pong') {
      return null;
    }
    final route = Uri.tryParse(url);
    if (route == null || route.hasScheme || route.hasAuthority) return null;
    final requestId = data['requestId'];
    final inviteId = data['inviteId'];
    final destination = switch ((route.path, data['type'])) {
      ('/' || '/discover' || '/notifications', 'pair_request') =>
        PushDestination.notifications,
      (final path, _) => switch (path) {
        '/pair' || '/pair/chat' || '/pair/games' => switch (data['type']) {
          'chat' => PushDestination.chat,
          'game_invite' => PushDestination.games,
          'free_together' => PushDestination.freeTogether,
          _ => switch (route.path) {
            '/pair/chat' => PushDestination.chat,
            '/pair/games' => PushDestination.games,
            _ => PushDestination.pair,
          },
        },
        '/profile' => PushDestination.profile,
        '/discover' => PushDestination.discover,
        '/' || '/notifications' => PushDestination.notifications,
        _ => null,
      },
    };
    if (destination == null) return null;
    final rawExpiry = data['expiresAt'];
    final expiresMs = rawExpiry == null
        ? null
        : int.tryParse(rawExpiry.toString());
    // Existing Android pushes carry epoch milliseconds. The persisted
    // Free Together inbox record carries an ISO server timestamp instead.
    final expiresAt = expiresMs != null &&
            expiresMs > 0 && expiresMs <= 8640000000000000
        ? DateTime.fromMillisecondsSinceEpoch(expiresMs)
        : destination == PushDestination.freeTogether && rawExpiry is String
            ? DateTime.tryParse(rawExpiry)
            : null;
    if (rawExpiry != null && expiresAt == null) return null;
    if (destination == PushDestination.freeTogether &&
        (data['pairId'] is! String ||
            (data['pairId'] as String).isEmpty ||
            data['matchId'] is! String ||
            (data['matchId'] as String).isEmpty ||
            expiresAt == null)) {
      return null;
    }
    return PushIntent._(
      destination,
      data['recipientId'] is String ? data['recipientId'] as String : null,
      data['pairId'] is String ? data['pairId'] as String : null,
      expiresAt,
      destination == PushDestination.notifications &&
              requestId is String &&
              requestId.isNotEmpty &&
              requestId.length <= 128
          ? requestId
          : null,
      destination == PushDestination.games &&
              inviteId is String &&
              inviteId.isNotEmpty &&
              inviteId.length <= 128
          ? inviteId
          : null,
    );
  }

  /// A push is a hint. Match it against the invite returned by game:sync,
  /// never against the game name (which can repeat on a later invite).
  static bool isActiveGameInvite(
    String expectedId,
    Map<String, dynamic>? liveInvite,
    String myId,
  ) => liveInvite?['inviteId'] == expectedId && liveInvite?['by'] != myId;

  bool expired(DateTime now) => expiresAt != null && !expiresAt!.isAfter(now);

  bool matchesAccount(String accountId) =>
      recipientId == null || recipientId == accountId;

  bool matchesPair(String? currentPairId) =>
      pairId == null || pairId == currentPairId;
}
