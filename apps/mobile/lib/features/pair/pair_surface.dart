import 'package:flutter/material.dart';

import '../../theme/pairzee_theme.dart';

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
                    child: LiquidPill(
                      selection: index,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: c.brandGrad,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: .69),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: c.cross.withValues(
                                alpha: c.isDark ? .47 : .25,
                              ),
                              blurRadius: 9,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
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
                              Icon(
                                icon,
                                size: 19,
                                color: selected == id ? c.onAccent : c.ink2,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                label,
                                textAlign: TextAlign.center,
                                style: Theme.of(context)
                                    .textTheme
                                    .labelSmall
                                    ?.copyWith(
                                      color:
                                          selected == id ? c.onAccent : c.ink2,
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
          const Color(0xFFEB8FB9),
          const Color(0xFF9464E2),
        ),
      PairGlassScene.arcade => (
          const Color(0xFFCC93F7),
          const Color(0xFF886AF2),
        ),
      PairGlassScene.cinema => (
          const Color(0xFFEA8DB4),
          const Color(0xFFA36CF3),
        ),
      PairGlassScene.studio => (
          const Color(0xFFF5A98F),
          const Color(0xFFBF79E9),
        ),
      PairGlassScene.conversation => (
          const Color(0xFFF3A2D2),
          const Color(0xFFB387ED),
        ),
    };
    final radiusValue = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radiusValue,
        boxShadow: [
          BoxShadow(
            color: bloom.withValues(alpha: c.isDark ? 0.27 : 0.21),
            blurRadius: 18,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radiusValue,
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
                        radius: radius,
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
      ),
    );
  }
}

class _PairLensPainter extends CustomPainter {
  const _PairLensPainter({
    required this.dark,
    required this.scene,
    required this.radius,
    required this.navel,
    required this.bloom,
  });

  final bool dark;
  final PairGlassScene scene;
  final double radius;
  final Color navel;
  final Color bloom;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final rounded = RRect.fromRectAndRadius(
      box.deflate(0.8),
      Radius.circular(radius),
    );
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
                const Color(0xFFFFF0E9),
                const Color(0xFFFCE7F2),
                const Color(0xFFEEDCF9),
              ],
        stops: const [0, 0.55, 1],
      ).createShader(box);
    canvas.drawRect(box, base);

    final focal = Offset(size.width * 0.94, size.height * 0.04);
    final pool = Paint()
      ..shader = RadialGradient(
        colors: [
          navel.withValues(alpha: dark ? 0.34 : 0.36),
          bloom.withValues(alpha: dark ? 0.15 : 0.17),
          Colors.transparent,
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
              Colors.white.withValues(alpha: dark ? .49 : .79),
              navel.withValues(alpha: .38),
              Colors.white.withValues(alpha: .08),
              bloom.withValues(alpha: dark ? .45 : .37),
            ],
          ).createShader(refraction),
      );
    }
    canvas.restore();

    canvas.drawRRect(
      rounded,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: dark ? .62 : .96),
            navel.withValues(alpha: .54),
            bloom.withValues(alpha: .51),
          ],
          stops: const [0, .42, 1],
        ).createShader(box),
    );
    final upper = Path()
      ..moveTo(radius * .55, radius * .33)
      ..quadraticBezierTo(radius * .86, 3, radius * 1.42, 3)
      ..lineTo(size.width * .65, 3);
    canvas.drawPath(
      upper,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.45
        ..shader = LinearGradient(
          colors: [
            Colors.white.withValues(alpha: dark ? .45 : .89),
            Colors.transparent,
          ],
        ).createShader(box),
    );
  }

  @override
  bool shouldRepaint(covariant _PairLensPainter old) =>
      old.dark != dark ||
      old.scene != scene ||
      old.radius != radius ||
      old.navel != navel ||
      old.bloom != bloom;
}
