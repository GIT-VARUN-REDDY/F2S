import 'dart:math';

/// Server-authoritative availability. No partner availability is exposed until
/// both people deliberately opt in. Remaining time is relative to serverNow
/// so a clock skew on either phone cannot invent a match.
class FreeTogetherStatus {
  const FreeTogetherStatus({
    required this.pairId,
    required this.serverNow,
    required this.myUntil,
    required this.overlapUntil,
    required this.matchId,
  });

  final String pairId;
  final DateTime serverNow;
  final DateTime? myUntil;
  final DateTime? overlapUntil;
  final String? matchId;

  factory FreeTogetherStatus.fromJson(Map<String, dynamic> json) {
    final pair = json['pairId'];
    final time = _iso(json['serverNow']);
    final own = _iso(json['myUntil']);
    final overlap = _iso(json['overlapUntil']);
    final match = json['matchId'];
    if (pair is! String ||
        pair.isEmpty ||
        time == null ||
        !json.containsKey('myUntil') ||
        !json.containsKey('overlapUntil') ||
        !json.containsKey('matchId') ||
        (json['myUntil'] != null && own == null) ||
        (json['overlapUntil'] != null && overlap == null) ||
        (match != null && (match is! String || match.isEmpty)) ||
        ((overlap == null) != (match == null)) ||
        (overlap != null && (own == null || overlap.isAfter(own))) ||
        (own != null && own.difference(time) > const Duration(minutes: 31))) {
      throw const FormatException('Invalid Free Together status');
    }
    return FreeTogetherStatus(
      pairId: pair,
      serverNow: time,
      myUntil: own,
      overlapUntil: overlap,
      matchId: match as String?,
    );
  }

  static DateTime? _iso(Object? value) =>
      value is String ? DateTime.tryParse(value)?.toUtc() : null;

  Duration get myWindow => _remaining(myUntil);
  Duration get sharedWindow => _remaining(overlapUntil);

  Duration _remaining(DateTime? end) {
    if (end == null || !end.isAfter(serverNow)) return Duration.zero;
    return end.difference(serverNow);
  }
}

typedef FreeTogetherLoader = Future<FreeTogetherStatus> Function(String pairId);
typedef FreeTogetherSubmitter =
    Future<FreeTogetherStatus> Function(
      String pairId,
      int? minutes,
      String requestId,
    );

/// Unique, opaque idempotency token; not a user identifier.
String freeTogetherRequestId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final raw = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${raw.substring(0, 8)}-${raw.substring(8, 12)}-'
      '${raw.substring(12, 16)}-${raw.substring(16, 20)}-${raw.substring(20)}';
}
