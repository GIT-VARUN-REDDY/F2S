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
        // Optimistic changes are shown immediately; only a failure needs text.
        final saveError = appState.moodSaveError;
        return LiquidGlassCard(
          strong: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      gradient: c.activePillGrad,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(Icons.face_retouching_natural_rounded,
                        color: c.activePillInk, size: 21),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text('Your mood',
                        style: Theme.of(context).textTheme.titleLarge),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                'Share how you feel. Your pair sees changes live.',
                style: TextStyle(color: c.ink3),
              ),
              ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: RoseglassArt(dark: c.isDark, focused: true),
                        foregroundPainter:
                            RoseglassRim(radius: 24, dark: c.isDark),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: MoodOrb(
                          mood: mood,
                          onCycle: enabled ? appState.setMoodOptimistic : null),
                    ),
                  ],
                ),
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
                      avatar: ExcludeSemantics(
                        child: Text(
                          option.emoji,
                          style: pairzeeEmojiStyle.copyWith(fontSize: 13),
                        ),
                      ),
                      label: Text(option.label),
                      selected: mood == option.id,
                      selectedColor: c.isDark
                          ? Color.alphaBlend(
                              c.ember.withValues(alpha: .22), c.bg2)
                          : c.activePillGrad.colors.first,
                      labelStyle: TextStyle(
                        fontWeight: mood == option.id
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: mood == option.id ? c.activePillInk : c.ink2,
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
              if (saveError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      saveError,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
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
