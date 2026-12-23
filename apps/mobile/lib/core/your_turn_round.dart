import 'dart:ui';

typedef YourTurnLoader = Future<YourTurnRound> Function(String pairId);
typedef YourTurnSubmitter =
    Future<YourTurnRound> Function(
      String pairId,
      String day,
      YourTurnDrawing drawing,
    );

class YourTurnDrawing {
  YourTurnDrawing(List<List<Offset>> strokes)
    : strokes = List.unmodifiable(strokes.map(List<Offset>.unmodifiable));

  static const maxStrokes = 48, maxPointsPerStroke = 96, maxTotalPoints = 2048;
  final List<List<Offset>> strokes;

  Map<String, Object> toJson() => {
    'strokes': [
      for (final stroke in strokes)
        {
          'points': [
            for (final p in stroke) [p.dx, p.dy],
          ],
        },
    ],
  };

  static YourTurnDrawing? fromJson(Object? data) {
    if (data is! Map || data['strokes'] is! List) return null;
    final raw = data['strokes'] as List;
    if (raw.isEmpty || raw.length > 64) return null;
    final strokes = <List<Offset>>[];
    var total = 0;
    for (final s in raw) {
      if (s is! Map || s['points'] is! List) return null;
      final points = s['points'] as List;
      if (points.isEmpty || points.length > 128) return null;
      total += points.length;
      if (total > maxTotalPoints) return null;
      final stroke = <Offset>[];
      for (final xy in points) {
        if (xy is! List ||
            xy.length != 2 ||
            xy.first is! num ||
            xy.last is! num) {
          return null;
        }
        final x = (xy.first as num).toDouble();
        final y = (xy.last as num).toDouble();
        if (!x.isFinite || !y.isFinite || x < 0 || y < 0 || x > 1 || y > 1) {
          return null;
        }
        stroke.add(Offset(x, y));
      }
      strokes.add(stroke);
    }
    return YourTurnDrawing(strokes);
  }
}

/// Server-owned, pair-scoped daily-task streak. Missing or malformed metadata
/// is treated as unavailable, never as a zero streak. A previous streak may
/// remain current while today's task is still open.
class YourTurnStreak {
  const YourTurnStreak({
    required this.currentDays,
    required this.bestDays,
    required this.completedToday,
  });

  final int currentDays, bestDays;
  final bool completedToday;

  static YourTurnStreak? tryFromJson(
    Object? raw, {
    required bool bothSubmitted,
  }) {
    if (raw is! Map) return null;
    final current = raw['currentDays'];
    final best = raw['bestDays'];
    final completed = raw['completedToday'];
    if (current is! int ||
        best is! int ||
        completed is! bool ||
        current < 0 ||
        best < current ||
        best > 100000 ||
        completed != bothSubmitted ||
        (completed && current == 0)) {
      return null;
    }
    return YourTurnStreak(
      currentDays: current,
      bestDays: best,
      completedToday: completed,
    );
  }
}

class YourTurnRound {
  const YourTurnRound({
    required this.pairId,
    required this.day,
    required this.prompt,
    required this.submitted,
    required this.partnerSubmitted,
    this.ownDrawing,
    this.partnerDrawing,
    this.streak,
  });

  final String pairId, day, prompt;
  final bool submitted, partnerSubmitted;
  final YourTurnDrawing? ownDrawing, partnerDrawing;
  final YourTurnStreak? streak;
  bool get canReveal =>
      submitted &&
      partnerSubmitted &&
      ownDrawing != null &&
      partnerDrawing != null;

  factory YourTurnRound.fromEnvelope(Map<String, dynamic> payload) {
    final data = payload['data'];
    if (data is! Map ||
        data['pairId'] is! String ||
        data['day'] is! String ||
        data['prompt'] is! String ||
        data['submitted'] is! bool ||
        data['partnerSubmitted'] is! bool) {
      throw const FormatException('Invalid Your Turn response');
    }
    final pairId = data['pairId'] as String;
    final day = data['day'] as String;
    final prompt = data['prompt'] as String;
    if (pairId.isEmpty ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(day) ||
        prompt.isEmpty ||
        prompt.length > 300) {
      throw const FormatException('Invalid Your Turn round');
    }
    final submitted = data['submitted'] == true;
    final partnerSubmitted = data['partnerSubmitted'] == true;
    return YourTurnRound(
      pairId: pairId,
      day: day,
      prompt: prompt,
      submitted: submitted,
      partnerSubmitted: partnerSubmitted,
      streak: YourTurnStreak.tryFromJson(
        data['streak'],
        bothSubmitted: submitted && partnerSubmitted,
      ),
      ownDrawing: submitted
          ? YourTurnDrawing.fromJson(data['ownDrawing'])
          : null,
      partnerDrawing: submitted && partnerSubmitted
          ? YourTurnDrawing.fromJson(data['partnerDrawing'])
          : null,
    );
  }
}
