enum PushDestination { discover, pair, chat, games, profile, notifications }

/// Navigation hint only; never substitutes for the application's authorized
/// reads or accepts an invite/call based on an untrusted push payload.
class PushIntent {
  const PushIntent._(this.destination, this.recipientId, this.pairId, this.expiresAt);

  final PushDestination destination;
  final String? recipientId;
  final String? pairId;
  final DateTime? expiresAt;

  static PushIntent? parse(String url, Map<String, dynamic> data) {
    final route = Uri.tryParse(url);
    if (route == null || route.hasScheme || route.hasAuthority) return null;
    final destination = switch (route.path) {
      '/pair' || '/pair/chat' || '/pair/games' => switch (data['type']) {
          'chat' => PushDestination.chat,
          'game_invite' => PushDestination.games,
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
    };
    if (destination == null) return null;
    final rawExpiry = data['expiresAt'];
    final expiresMs = rawExpiry == null ? null : int.tryParse(rawExpiry.toString());
    if (rawExpiry != null &&
        (expiresMs == null || expiresMs <= 0 || expiresMs > 8640000000000000)) {
      return null;
    }
    return PushIntent._(
      destination,
      data['recipientId'] is String ? data['recipientId'] as String : null,
      data['pairId'] is String ? data['pairId'] as String : null,
      expiresMs == null ? null : DateTime.fromMillisecondsSinceEpoch(expiresMs),
    );
  }

  bool expired(DateTime now) => expiresAt != null && !expiresAt!.isAfter(now);

  bool matchesAccount(String accountId) =>
      recipientId == null || recipientId == accountId;

  bool matchesPair(String? currentPairId) =>
      pairId == null || pairId == currentPairId;
}
