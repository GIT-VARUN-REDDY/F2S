import 'package:flutter/material.dart';
import '../../theme/pairzee_theme.dart';

/// Only primary destinations are present. The selection travels continuously
/// across the bar; all three buttons retain a full-width touch target.
class PairzeeBottomNav extends StatelessWidget {
  const PairzeeBottomNav({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 340);
    const labels = ['Home', 'Hangout', 'Settings'];
    const icons = [
      Icons.home_outlined,
      Icons.sports_esports_outlined,
      Icons.settings_outlined,
    ];
    const activeIcons = [
      Icons.home_rounded,
      Icons.sports_esports_rounded,
      Icons.settings_rounded,
    ];
    return Material(
      color: c.glassSolid,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.symmetric(horizontal: 24),
        child: SizedBox(
          height: 60,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth / 3;
              final pillWidth = width.clamp(48.0, 64.0).toDouble();
              return Stack(
                alignment: Alignment.center,
                children: [
                  AnimatedPositioned(
                    duration: duration,
                    curve: const Cubic(.22, 1, .36, 1),
                    left: width * selected + (width - pillWidth) / 2,
                    width: pillWidth,
                    top: 8,
                    bottom: 8,
                    child: DecoratedBox(
                      key: const ValueKey('bottom-nav-selection'),
                      decoration: BoxDecoration(
                        color: c.isDark
                            ? Color.lerp(c.glassSolid, c.tide, .23)
                            : Color.lerp(c.glassSolid, c.tide, .15),
                        borderRadius: BorderRadius.circular(28),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < labels.length; i++)
                        Expanded(
                          child: Semantics(
                            selected: i == selected,
                            button: true,
                            label: labels[i],
                            child: Tooltip(
                              message: labels[i],
                              excludeFromSemantics: true,
                              child: InkWell(
                                key: ValueKey('bottom-nav-$i'),
                                borderRadius: BorderRadius.circular(28),
                                onTap: () => onSelected(i),
                                child: SizedBox.expand(
                                  child: ExcludeSemantics(
                                    child: Icon(
                                      i == selected ? activeIcons[i] : icons[i],
                                      size: 25,
                                      color: i == selected ? c.ink : c.ink3,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
