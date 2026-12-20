import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../theme/pairzee_theme.dart';

enum VibeActivity { games, draw, watch, call, chat }

const _starterOrder = [
  VibeActivity.draw,
  VibeActivity.watch,
  VibeActivity.chat,
  VibeActivity.games,
  VibeActivity.call,
];

/// Suggestions use only the current mood values; they don't change either mood
/// or imply that the other person selected this activity.
List<VibeActivity> vibeSuggestions(String? myMood, String? partnerMood) {
  final moods = [myMood, partnerMood]
      .map(moodForId)
      .whereType<MoodDef>()
      .map((mood) => mood.id)
      .toList(growable: false);
  final scores = <VibeActivity, int>{
    for (final (index, activity) in _starterOrder.indexed) activity: -index,
  };
  for (final mood in moods) {
    final picks = switch (mood) {
      'happy' || 'excited' || 'play' || 'adventure' => [
          VibeActivity.games,
          VibeActivity.draw,
          VibeActivity.call
        ],
      'sad' || 'worried' => [
          VibeActivity.chat,
          VibeActivity.draw,
          VibeActivity.watch
        ],
      'tired' || 'sleepy' || 'calm' || 'chilling' || 'watch' => [
          VibeActivity.watch,
          VibeActivity.draw,
          VibeActivity.chat
        ],
      'affectionate' => [
          VibeActivity.call,
          VibeActivity.chat,
          VibeActivity.watch,
        ],
      'chat' => [VibeActivity.chat, VibeActivity.call, VibeActivity.draw],
      'focus' => [VibeActivity.chat, VibeActivity.draw, VibeActivity.watch],
      _ => _starterOrder,
    };
    for (final (index, activity) in picks.take(3).indexed) {
      scores[activity] = scores[activity]! + [10, 6, 3][index];
    }
    if (['sad', 'worried', 'tired', 'sleepy', 'focus'].contains(mood)) {
      scores[VibeActivity.games] = scores[VibeActivity.games]! - 12;
      scores[VibeActivity.call] = scores[VibeActivity.call]! - 6;
    }
  }
  return List.of(_starterOrder)
    ..sort((left, right) {
      final score = scores[right]!.compareTo(scores[left]!);
      return score != 0
          ? score
          : _starterOrder.indexOf(left).compareTo(_starterOrder.indexOf(right));
    });
}

class VibeTogetherButton extends StatefulWidget {
  const VibeTogetherButton({
    super.key,
    this.myMood,
    this.partnerMood,
    required this.onSelected,
  });

  final String? myMood, partnerMood;
  final ValueChanged<VibeActivity> onSelected;

  @override
  State<VibeTogetherButton> createState() => _VibeTogetherButtonState();
}

class _VibeTogetherButtonState extends State<VibeTogetherButton> {
  bool _showing = false;

  Future<void> _open() async {
    if (_showing) return;
    _showing = true;
    try {
      final selected = await showModalBottomSheet<VibeActivity>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (context) => _VibeSheet(
          myMood: widget.myMood,
          partnerMood: widget.partnerMood,
        ),
      );
      if (mounted && selected != null) widget.onSelected(selected);
    } finally {
      _showing = false;
    }
  }

  @override
  Widget build(BuildContext context) => FilledButton(
        onPressed: _open,
        style: FilledButton.styleFrom(minimumSize: const Size(48, 50)),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.auto_awesome_rounded, size: 18),
            SizedBox(width: 8),
            Flexible(child: Text('Vibe Together', textAlign: TextAlign.center)),
          ],
        ),
      );
}

class _VibeSheet extends StatefulWidget {
  const _VibeSheet({this.myMood, this.partnerMood});
  final String? myMood, partnerMood;

  @override
  State<_VibeSheet> createState() => _VibeSheetState();
}

class _VibeSheetState extends State<_VibeSheet> {
  int _index = 0;
  bool _picking = false;
  String? _temporaryMood;

  @override
  Widget build(BuildContext context) {
    final myMood = _temporaryMood ?? widget.myMood;
    final suggestions = vibeSuggestions(myMood, widget.partnerMood);
    final activity = suggestions[_index];
    final explanation = switch ((
      moodForId(myMood) != null,
      moodForId(widget.partnerMood) != null
    )) {
      (true, true) => 'An idea based on both current moods.',
      (true, false) => 'An idea based on your current mood.',
      (false, true) => 'An idea based on your pair’s current mood.',
      (false, false) => 'An easy place to start, no mood needed.',
    };
    final c = PairzeeColors.of(context);
    final theme = Theme.of(context).textTheme;
    final (icon, title, note, action) = switch (activity) {
      VibeActivity.games => (
          Icons.sports_esports_rounded,
          'Play a quick round',
          'Start with Tic-Tac-Toe or pick another game you both like.',
          'Open Games',
        ),
      VibeActivity.draw => (
          Icons.brush_rounded,
          'Make a little doodle',
          'Draw the first shape, then take turns adding to it.',
          'Open Draw',
        ),
      VibeActivity.watch => (
          Icons.play_circle_outline_rounded,
          'Watch something together',
          'Pick a short video or a song you could both use right now.',
          'Open Watch',
        ),
      VibeActivity.call => (
          Icons.call_outlined,
          'Make time for a quick call',
          'Ask each other for one good thing from today.',
          'Go to Calls',
        ),
      VibeActivity.chat => (
          Icons.chat_bubble_outline_rounded,
          'Start a gentle conversation',
          'Try: “What’s one small thing that would make today better?”',
          'Open Chat',
        ),
    };
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: SingleChildScrollView(
        child: LiquidGlassCard(
          blur: 10,
          strong: true,
          radius: 26,
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'What are we feeling today?',
                      style: theme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close Vibe Together',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Text(
                explanation,
                style: theme.bodySmall?.copyWith(color: c.ink2),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: () => setState(() => _picking = !_picking),
                  child: Text(_temporaryMood == null
                      ? 'Pick my mood'
                      : 'My mood: ${moodForId(_temporaryMood)!.label}'),
                ),
              ),
              if (_picking) ...[
                Text('Only for this suggestion. Your saved mood won’t change.',
                    style: theme.bodySmall?.copyWith(color: c.ink2)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 2,
                  children: [
                    for (final mood in kMoods)
                      Semantics(
                        selected: myMood == mood.id,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            backgroundColor:
                                myMood == mood.id ? c.glass3 : null,
                          ),
                          onPressed: () => setState(() {
                            _temporaryMood = mood.id;
                            _index = 0;
                            _picking = false;
                          }),
                          child: Text(mood.label, textAlign: TextAlign.center),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 6),
              Semantics(
                liveRegion: true,
                child: LiquidGlassCard(
                  padding: const EdgeInsets.all(14),
                  radius: 18,
                  solid: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, color: c.ember, size: 22),
                      const SizedBox(height: 6),
                      Text(title, style: theme.titleMedium),
                      const SizedBox(height: 4),
                      Text(note, style: theme.bodyMedium),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(activity),
                style: FilledButton.styleFrom(minimumSize: const Size(48, 50)),
                child: Text(action, textAlign: TextAlign.center),
              ),
              TextButton(
                onPressed: () => setState(
                  () => _index = (_index + 1) % suggestions.length,
                ),
                child: const Text('Try another idea'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
