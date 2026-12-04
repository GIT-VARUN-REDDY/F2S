import 'package:flutter/material.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../theme/pairzee_theme.dart';
import 'mood_orb.dart';

class MoodCard extends StatelessWidget {
  const MoodCard({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final c = PairzeeColors.of(context);
        final mood = appState.user?.mood;
        final enabled = appState.user != null && !appState.moodSaving;
        final liveStatus = appState.moodSaveError ??
            (appState.moodSaving ? 'Saving your mood…' : null);
        return LiquidGlassCard(
          strong: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Your mood', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                'Share how you feel. Your pair sees changes live.',
                style: TextStyle(color: c.ink3),
              ),
              MoodOrb(
                mood: mood,
                onCycle: enabled ? appState.setMoodOptimistic : null,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                alignment: WrapAlignment.center,
                children: [
                  for (final option in kMoods)
                    ChoiceChip(
                      key: ValueKey('mood-${option.id}'),
                      avatar: ExcludeSemantics(child: Text(option.emoji)),
                      label: Text(option.label),
                      selected: mood == option.id,
                      selectedColor: c.ember.withValues(
                        alpha: c.isDark ? 0.22 : 0.13,
                      ),
                      backgroundColor: c.glass2,
                      onSelected: enabled
                          ? (selected) {
                              if (selected) {
                                appState.setMoodOptimistic(option.id);
                              }
                            }
                          : null,
                    ),
                ],
              ),
              if (mood != null)
                Center(
                  child: TextButton(
                    onPressed:
                        enabled ? () => appState.setMoodOptimistic(null) : null,
                    child: const Text('Clear mood'),
                  ),
                ),
              if (liveStatus != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      liveStatus,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: appState.moodSaveError == null
                            ? c.ink3
                            : Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
