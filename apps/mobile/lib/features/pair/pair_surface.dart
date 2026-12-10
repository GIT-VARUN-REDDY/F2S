import 'package:flutter/material.dart';

import '../../theme/pairzee_theme.dart';

/// A quiet, consistent focal header for the three activities in Pair Space.
class PairActivityHeading extends StatelessWidget {
  const PairActivityHeading({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final text = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            gradient: c.activePillGrad,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, size: 21, color: c.activePillInk),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                  header: true, child: Text(title, style: text.titleLarge)),
              if (subtitle != null) ...[
                const SizedBox(height: 3),
                Text(subtitle!, style: text.bodySmall),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// A single indicator glides between stable tab hit areas instead of animating
/// separate pills or changing the tab widths.
class PairActivityTabs extends StatelessWidget {
  const PairActivityTabs({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final int selected;
  final ValueChanged<int> onSelected;

  static const _tabs = [
    (0, 'Games', Icons.sports_esports_outlined),
    (2, 'Draw', Icons.brush_outlined),
    (3, 'Watch', Icons.play_circle_outline_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 230);
    final index = _tabs.indexWhere((item) => item.$1 == selected);
    return LiquidGlassCard(
      radius: 22,
      padding: const EdgeInsets.all(4),
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (index >= 0)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedAlign(
                  duration: duration,
                  curve: const Cubic(0.22, 1, 0.36, 1),
                  alignment: Alignment((index - 1).toDouble(), 0),
                  child: FractionallySizedBox(
                    widthFactor: 1 / 3,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: c.activePillGrad,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: c.edgeStrong),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Row(
            children: [
              for (final (id, label, icon) in _tabs)
                Expanded(
                  child: Semantics(
                    selected: selected == id,
                    button: true,
                    child: InkWell(
                      onTap: () => onSelected(id),
                      borderRadius: BorderRadius.circular(18),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 56),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(icon,
                                  size: 19,
                                  color: selected == id
                                      ? c.activePillInk
                                      : c.ink2),
                              const SizedBox(height: 3),
                              Text(
                                label,
                                textAlign: TextAlign.center,
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      color: selected == id
                                          ? c.activePillInk
                                          : c.ink2,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
