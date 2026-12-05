typedef GrowthPick = ({int choice, int guess});

class GrowthChallenge {
  const GrowthChallenge({
    required this.id,
    required this.prompt,
    required this.choices,
    required this.mine,
    required this.partnerDone,
    required this.reveal,
  });
  final String id;
  final String prompt;
  final List<String> choices;
  final GrowthPick? mine;
  final bool partnerDone;
  final GrowthPick? reveal;

  static GrowthChallenge? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final prompt = raw['prompt'];
    final choices = raw['choices'];
    if (id is! String ||
        id.isEmpty ||
        prompt is! String ||
        prompt.isEmpty ||
        choices is! List ||
        choices.length != 2 ||
        choices.any((value) => value is! String || value.isEmpty)) {
      return null;
    }
    GrowthPick? readPick(Object? value) {
      if (value is! Map) return null;
      final choice = value['choice'];
      final guess = value['guess'];
      if (choice is! int ||
          guess is! int ||
          choice < 0 ||
          choice >= choices.length ||
          guess < 0 ||
          guess >= choices.length) {
        return null;
      }
      return (choice: choice, guess: guess);
    }

    final mine = readPick(raw['mine']);
    final partnerDone = raw['partnerDone'] == true;
    return GrowthChallenge(
      id: id,
      prompt: prompt,
      choices: List<String>.unmodifiable(choices.cast<String>()),
      mine: mine,
      partnerDone: partnerDone,
      reveal: mine != null && partnerDone ? readPick(raw['reveal']) : null,
    );
  }
}

class GrowthStatus {
  const GrowthStatus({
    required this.enabled,
    this.matchingStartsAt,
    this.matchingEndsAt,
    this.today,
    this.weekCount,
  });

  factory GrowthStatus.fromJson(Map<String, dynamic> json) {
    if (json['enabled'] != true) return const GrowthStatus(enabled: false);
    DateTime? readTime(Object? value) =>
        value is String ? DateTime.tryParse(value)?.toLocal() : null;
    final pilot = json['pilot'];
    final count = json['weekCount'];
    final start = pilot is Map ? readTime(pilot['matchingStartsAt']) : null;
    final end = pilot is Map ? readTime(pilot['matchingEndsAt']) : null;
    final validDates = start != null && end != null && end.isAfter(start);
    return GrowthStatus(
      enabled: true,
      matchingStartsAt: validDates ? start : null,
      matchingEndsAt: validDates ? end : null,
      today: GrowthChallenge.fromJson(json['today']),
      weekCount: count is int && count >= 0 ? count : null,
    );
  }

  final bool enabled;
  final DateTime? matchingStartsAt;
  final DateTime? matchingEndsAt;
  final GrowthChallenge? today;
  final int? weekCount;
}

String? parseGrowthInvite(String input) {
  var value = input.trim();
  final uri = Uri.tryParse(value);
  if (uri != null && uri.hasScheme) {
    if (uri.scheme != 'https' ||
        uri.authority != 'pairzee.vercel.app' ||
        uri.path != '/invite' ||
        uri.hasQuery) {
      return null;
    }
    value = uri.fragment;
  }
  value = value.toUpperCase();
  if (value.length != 8) return null;
  return RegExp(r'^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{8}$').hasMatch(value)
      ? value
      : null;
}

String growthInviteText(String code) =>
    'Think we’d pick the same answer? Try a 30-second Same Brain challenge with me on Pairzee. '
    'Open Discover → Private invite and enter this code: $code\n'
    'https://pairzee.vercel.app/invite#$code';
