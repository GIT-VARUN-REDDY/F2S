import 'package:flutter/material.dart';

import '../../theme/pairzee_theme.dart';

class DiscoverTutorial extends StatelessWidget {
  const DiscoverTutorial({
    super.key,
    required this.step,
    required this.onDismiss,
    required this.onBack,
    required this.onNext,
  });

  static const lastStep = 3;
  static const backdrop = Color(0x4D000000); // 30% black, rounded to 8 bits.
  static const _steps = [
    (
      icon: Icons.tune_rounded,
      label: 'FIND YOUR PEOPLE',
      title: 'Make Discover yours',
      body: 'Use Filters to narrow by age, distance, interests, and more.',
    ),
    (
      icon: Icons.swipe_rounded,
      label: 'BROWSE PROFILES',
      title: 'Swipe at your pace',
      body: 'Swipe left for the next person, or right to revisit the last one.',
    ),
    (
      icon: Icons.favorite_border_rounded,
      label: 'SHOW INTEREST',
      title: 'Give them a heart',
      body:
          'Tap either side of a photo to see more. Tap the heart if you like their profile.',
    ),
    (
      icon: Icons.link_rounded,
      label: 'CONNECT SAFELY',
      title: 'Send a pair request',
      body:
          'If they accept, you get a private Pair Space. Use the flag on any profile to report or block.',
    ),
  ];

  final int step;
  final VoidCallback onDismiss;
  final VoidCallback onBack;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final content = _steps[step];
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return BlockSemantics(
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ModalBarrier(
            key: ValueKey('discover-tutorial-backdrop'),
            dismissible: false,
            color: backdrop,
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, viewport) => SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: (viewport.maxHeight - 40).clamp(
                      0.0,
                      double.infinity,
                    ),
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Semantics(
                        scopesRoute: true,
                        explicitChildNodes: true,
                        namesRoute: true,
                        label: 'Discover tutorial',
                        child: FocusScope(
                          autofocus: true,
                          child: Material(
                            color: colors.surface,
                            borderRadius: BorderRadius.circular(28),
                            clipBehavior: Clip.antiAlias,
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                20,
                                12,
                                20,
                                18,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'DISCOVER GUIDE',
                                          style: theme.textTheme.labelMedium
                                              ?.copyWith(
                                            color: colors.onSurfaceVariant,
                                            letterSpacing: 1.2,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: onDismiss,
                                        child: const Text('Skip'),
                                      ),
                                    ],
                                  ),
                                  Semantics(
                                    label:
                                        'Step ${step + 1} of ${_steps.length}',
                                    child: ExcludeSemantics(
                                      child: Row(
                                        children: [
                                          for (var i = 0;
                                              i < _steps.length;
                                              i++) ...[
                                            if (i != 0)
                                              const SizedBox(width: 5),
                                            Expanded(
                                              child: DecoratedBox(
                                                decoration: BoxDecoration(
                                                  color: i <= step
                                                      ? colors.primary
                                                      : colors
                                                          .surfaceContainerHighest,
                                                  borderRadius:
                                                      BorderRadius.circular(99),
                                                ),
                                                child: const SizedBox(
                                                  height: 4,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 22),
                                  AnimatedSwitcher(
                                    duration: reduceMotion
                                        ? Duration.zero
                                        : const Duration(milliseconds: 200),
                                    child: Column(
                                      key: ValueKey(step),
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Icon(
                                          content.icon,
                                          color: colors.primary,
                                          size: 34,
                                        ),
                                        const SizedBox(height: 10),
                                        Text(
                                          content.label,
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 1.15,
                                            color: colors.primary,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          content.title,
                                          style: theme.textTheme.headlineSmall
                                              ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                            color: colors.onSurface,
                                          ),
                                        ),
                                        const SizedBox(height: 7),
                                        Text(
                                          content.body,
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                            height: 1.45,
                                            color: colors.onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 18),
                                  if (step > 0)
                                    Align(
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                      child: TextButton.icon(
                                        onPressed: onBack,
                                        icon: const Icon(
                                          Icons.arrow_back_rounded,
                                          size: 18,
                                        ),
                                        label: const Text('Back'),
                                      ),
                                    ),
                                  PairzeeGradientButton(
                                    label: step == lastStep ? 'Got it' : 'Next',
                                    icon: step == lastStep
                                        ? Icons.check_rounded
                                        : Icons.arrow_forward_rounded,
                                    onPressed: onNext,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
