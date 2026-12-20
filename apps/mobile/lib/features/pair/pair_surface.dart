import 'package:flutter/material.dart';

import '../../theme/pairzee_theme.dart';
import 'pair_pill_preferences.dart';

BoxDecoration pairCinematicGlass(PairzeeColors c, {double radius = 22}) {
  final neutral = c.customSurface ?? c.glassSolid;
  return BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(
      color: c.isDark ? const Color(0x29BCB0D8) : const Color(0xEFFFFFFF),
    ),
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      stops: const [0, .26, .70, 1],
      colors: c.isDark
          ? [
              Color.alphaBlend(const Color(0x25AA97DB), neutral),
              neutral.withValues(alpha: .84),
              Color.alphaBlend(const Color(0x23000000), neutral)
                  .withValues(alpha: .88),
              Color.alphaBlend(const Color(0x1E9585CF), neutral),
            ]
          : [
              Colors.white.withValues(alpha: .90),
              Color.alphaBlend(const Color(0x36CCC0ED), neutral)
                  .withValues(alpha: .67),
              Color.alphaBlend(const Color(0x35BBC9F3), neutral)
                  .withValues(alpha: .72),
              Colors.white.withValues(alpha: .78),
            ],
    ),
  );
}

/// A static ambient layer behind the activity cards. The specular edge and
/// translucent fill pick up this tint without blurring the scrolling view.
class PairSpaceGlassBackdrop extends StatelessWidget {
  const PairSpaceGlassBackdrop({super.key});

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final accent = c.customAccent ??
        (c.isDark ? const Color(0xFF9A79E1) : const Color(0xFFD5C4F5));
    return IgnorePointer(
      child: RepaintBoundary(
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [c.bg, c.bg2, c.bg],
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(-.88, -.78),
                  radius: 1.18,
                  stops: const [0, .52, 1],
                  colors: [
                    accent.withValues(alpha: c.isDark ? .17 : .48),
                    accent.withValues(alpha: c.isDark ? .055 : .14),
                    accent.withAlpha(0),
                  ],
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(.9, .21),
                  radius: .92,
                  colors: [
                    const Color(0xFF9AAEF4)
                        .withValues(alpha: c.isDark ? .075 : .22),
                    const Color(0x009AAEF4),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A quiet, consistent focal header for the three activities in Pair Space.
class PairActivityHeading extends StatelessWidget {
  const PairActivityHeading({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.scene,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final PairGlassScene? scene;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final text = Theme.of(context).textTheme;
    final label = Row(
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
                header: true,
                child: Text(title, style: text.titleLarge),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 3),
                Text(subtitle!, style: text.bodySmall),
              ],
            ],
          ),
        ),
      ],
    );
    return scene == null
        ? label
        : PairFocalGlass(
            scene: scene!,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
            radius: 20,
            child: label,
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
    this.palette = PairPillPalette.defaults,
    this.cinematic = false,
  });

  final int selected;
  final ValueChanged<int> onSelected;

  final PairPillPalette palette;
  final bool cinematic;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 230);
    final index = palette.activities.indexWhere((item) => item.tab == selected);
    final selectedTint = index < 0 ? const PairPillTint()
        : palette.of(palette.activities[index]);
    final selectedFill = selectedTint.background ??
        (selectedTint.label == null ? null : c.brandGrad.colors.first);
    Color? fillFor(PairPill pill) {
      final tint = palette.of(pill);
      return pill.tab == selected ? selectedFill :
          (tint.background ?? (tint.label == null ? null : c.glass2.withValues(alpha: 1)));
    }
    Color labelFor(PairPill pill) {
      final ink = pill.tab == selected ? c.onAccent : c.ink2;
      final fill = fillFor(pill);
      return fill == null ? ink : palette.of(pill).readableLabel(ink,
          defaultBackground: fill);
    }
    final row = Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: Row(children: [
                for (final pill in palette.activities)
                  Expanded(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: selected == pill.tab ? null : fillFor(pill),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
              ]),
            ),
          ),
          if (cinematic)
            Positioned.fill(
              child: IgnorePointer(child: Row(
                children: [
                  const Spacer(),
                  Container(width: 1, height: 18, color: c.edgeStrong),
                  const Spacer(),
                  Container(width: 1, height: 18, color: c.edgeStrong),
                  const Spacer(),
                ],
              )),
            ),
          if (index >= 0)
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedAlign(
                  duration: duration,
                  curve: const Cubic(0.22, 1, 0.36, 1),
                  alignment: AlignmentDirectional((index - 1).toDouble(), cinematic ? 1 : 0),
                  child: FractionallySizedBox(
                    widthFactor: 1 / 3,
                    heightFactor: cinematic ? .11 : 1,
                    child: cinematic ? Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: DecoratedBox(decoration: BoxDecoration(
                        color: c.isDark ? const Color(0xffbea7f8) : const Color(0xff7656c7),
                        borderRadius: BorderRadius.circular(12),
                      )),
                    ) : LiquidPill(
                      selection: index,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: selectedFill,
                          gradient: selectedFill == null ? c.brandGrad : null,
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Row(
            children: [
              for (final pill in palette.activities)
                Expanded(
                  child: Semantics(
                    selected: selected == pill.tab,
                    button: true,
                    child: InkWell(
                      onTap: () => onSelected(pill.tab!),
                      borderRadius: BorderRadius.circular(18),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: cinematic ? 43 : 56),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (!cinematic) Icon(
                                pill.icon,
                                size: 19,
                                color: labelFor(pill),
                              ),
                              if (!cinematic) const SizedBox(height: 3),
                              Text(
                                pill.label,
                                textAlign: TextAlign.center,
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      color: cinematic ? c.ink : labelFor(pill),
                                      fontSize: cinematic ? 15 : null,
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
    );
    return cinematic
        ? DecoratedBox(
            decoration: pairCinematicGlass(c, radius: 25),
            child: Padding(padding: const EdgeInsets.all(2), child: row),
          )
        : LiquidGlassCard(
            showShadow: false, radius: 22,
            padding: const EdgeInsets.all(4), child: row,
          );
  }
}

enum PairGlassScene { identity, arcade, cinema, studio, conversation }

/// Composited from static gradients and an isolated, noninteractive lens layer.
/// No blur shader, ticker, hit box, or platform surface is added.
class PairFocalGlass extends StatelessWidget {
  const PairFocalGlass({
    super.key,
    required this.scene,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 24,
  });

  final PairGlassScene scene;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final (navel, bloom) = switch (scene) {
      PairGlassScene.identity => (
          const Color(0xFFC3AAEE),
          const Color(0xFF9464E2),
        ),
      PairGlassScene.arcade => (
          const Color(0xFFCC93F7),
          const Color(0xFF886AF2),
        ),
      PairGlassScene.cinema => (
          const Color(0xFFB9ABEF),
          const Color(0xFFA36CF3),
        ),
      PairGlassScene.studio => (
          const Color(0xFFBBB7FA),
          const Color(0xFFBF79E9),
        ),
      PairGlassScene.conversation => (
          const Color(0xFFD2B2EC),
          const Color(0xFFB387ED),
        ),
    };
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _PairLensPainter(
                      dark: c.isDark,
                      scene: scene,
                      navel: navel,
                      bloom: bloom,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: padding,
            child: Material(type: MaterialType.transparency, child: child),
          ),
        ],
      ),
    );
  }
}

class _PairLensPainter extends CustomPainter {
  const _PairLensPainter({
    required this.dark,
    required this.scene,
    required this.navel,
    required this.bloom,
  });

  final bool dark;
  final PairGlassScene scene;
  final Color navel;
  final Color bloom;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final base = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: dark
            ? [
                const Color(0xFF34213D),
                const Color(0xFF241730),
                const Color(0xFF452450),
              ]
            : [
                const Color(0xFFF9F7FF),
                const Color(0xFFF1ECFC),
                const Color(0xFFE6E9FA),
              ],
        stops: const [0, 0.55, 1],
      ).createShader(box);
    canvas.drawRect(box, base);

    final focal = Offset(size.width * 0.94, size.height * 0.04);
    final pool = Paint()
      ..shader = RadialGradient(
        colors: [
          navel.withValues(alpha: dark ? 0.20 : 0.36),
          bloom.withValues(alpha: dark ? 0.09 : 0.17),
          bloom.withAlpha(0),
        ],
        stops: const [0, 0.57, 1],
      ).createShader(
        Rect.fromCircle(
          center: focal,
          radius: (size.width * .48).clamp(38, 210).toDouble(),
        ),
      );
    canvas.drawRect(box, pool);

    final isIdentity = scene == PairGlassScene.identity;
    final art = (size.height * .83).clamp(37.0, isIdentity ? 160.0 : 94.0);
    final center = Offset(size.width - art * .11, size.height * .40);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(scene == PairGlassScene.studio ? -.27 : -.44);
    for (var i = 0; i < (isIdentity ? 3 : 2); i++) {
      final inset = i * (art * .082);
      final refraction = Rect.fromCenter(
        center: Offset(i * -8.0, i * 4.0),
        width: art * 1.31 - inset,
        height: art * .66 - inset,
      );
      canvas.drawOval(
        refraction,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = i == 0 ? 6.0 : 1.4
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              (dark ? navel : Colors.white).withValues(alpha: dark ? .28 : .79),
              navel.withValues(alpha: dark ? .24 : .38),
              (dark ? bloom : Colors.white).withValues(alpha: .08),
              bloom.withValues(alpha: dark ? .25 : .37),
            ],
          ).createShader(refraction),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PairLensPainter old) =>
      old.dark != dark ||
      old.scene != scene ||
      old.navel != navel ||
      old.bloom != bloom;
}
