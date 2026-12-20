import 'package:flutter/material.dart';

import '../../theme/pairzee_theme.dart';
import '../pair/pair_space_screen.dart' show ChatUnreadDot;

const _navScale = 1.05 * 1.05;
const _glideDuration = Duration(milliseconds: 320);
const _glideCurve = Cubic(0.23, 0.72, 0.30, 1);

class RoseglassNavigation extends StatelessWidget {
  const RoseglassNavigation({
    super.key,
    required this.index,
    required this.hasUnreadChat,
    required this.showDiscover,
    required this.onSelect,
  });

  final int index;
  final bool hasUnreadChat;
  final bool showDiscover;
  final ValueChanged<int> onSelect;
  static const _labels = ['Discover', 'Pair Space', 'Profile'];
  static const _icons = [
    Icons.explore_outlined,
    Icons.link_rounded,
    Icons.person_outline_rounded,
  ];
  static const _selectedIcons = [
    Icons.explore_rounded,
    Icons.link_rounded,
    Icons.person_rounded,
  ];

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _glideDuration;
    final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final extent = 52 * _navScale + (scale > 1.3 ? 16.0 : 0.0);
    final visible = showDiscover ? const [0, 1, 2] : const [1, 2];
    final slot = visible.indexOf(index);
    final selectedIndex = slot < 0 ? 0 : slot;
    return SizedBox(
      height: extent,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final slotWidth = constraints.maxWidth / visible.length;
          final inset = (slotWidth * 0.035).clamp(2.0, 4.0).toDouble();
          final inline = slotWidth >= 132 && scale <= 1.20;
          final custom = c.customAccent != null;
          final fill = custom ? c.activePillGrad : LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomRight,
            colors: c.isDark
                ? const [Color(0xFF64517D), Color(0xFF433754), Color(0xFF55416D)]
                : const [Color(0xFFF9F1FF), Color(0xFFE5CDF8), Color(0xFFF7ECFC)],
            stops: const [0, 0.56, 1],
          );
          return Stack(
            fit: StackFit.expand,
            children: [
              TweenAnimationBuilder<double>(
                key: ValueKey((visible.length, duration)),
                tween: Tween<double>(end: selectedIndex.toDouble()),
                duration: duration,
                curve: _glideCurve,
                child: DecoratedBox(
                  key: const ValueKey('roseglass-nav-indicator'),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    gradient: fill,
                    border: Border.all(
                      color: c.isDark
                          ? const Color(0x888C75AD)
                          : const Color(0xDAFFFFFF),
                    ),
                  ),
                ),
                builder: (context, position, child) => PositionedDirectional(
                  start: position.clamp(0.0, visible.length - 1.0).toDouble() *
                          slotWidth +
                      inset,
                  width: slotWidth - 2 * inset,
                  top: 2,
                  bottom: 2,
                  child: IgnorePointer(child: child),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: List.generate(visible.length, (slot) {
                  final i = visible[slot];
                  final selected = slot == selectedIndex;
                  final fg = selected
                      ? (custom ? c.activePillInk : c.isDark
                          ? const Color(0xFFF9F0FF)
                          : const Color(0xFF332640))
                      : c.ink2;
                  final unread = i == 1 && hasUnreadChat;
                  void select() => onSelect(i);
                  return Expanded(
                    child: Semantics(
                      button: true,
                      selected: selected,
                      label: unread ? '${_labels[i]}, unread chat' : _labels[i],
                      onTap: select,
                      excludeSemantics: true,
                      child: SpringTap(
                        onTap: select,
                        child: Flex(
                          direction: inline ? Axis.horizontal : Axis.vertical,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Icon(
                                  selected ? _selectedIcons[i] : _icons[i],
                                  size: 22,
                                  color: fg,
                                ),
                                if (unread)
                                  const PositionedDirectional(
                                    end: -6,
                                    top: -2,
                                    child: ChatUnreadDot(),
                                  ),
                              ],
                            ),
                            SizedBox(width: inline ? 5 : 0, height: inline ? 0 : 2),
                            Flexible(
                              child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Text(
                                _labels[i],
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: fg,
                                  height: 1.13,
                                  fontSize: inline ? 14 : 11.5,
                                  fontWeight:
                                      selected ? FontWeight.w800 : FontWeight.w600,
                                ),
                              ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ],
          );
        },
      ),
    );
  }
}
