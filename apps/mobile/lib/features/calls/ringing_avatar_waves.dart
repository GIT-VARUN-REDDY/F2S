import 'package:flutter/material.dart';

/// Decorative ringing waves. This widget neither starts nor controls audio.
class RingingAvatarWaves extends StatefulWidget {
  const RingingAvatarWaves({
    super.key,
    required this.colors,
    required this.child,
  }) : assert(colors.length >= 2);

  final List<Color> colors;
  final Widget child;

  @override
  State<RingingAvatarWaves> createState() => _RingingAvatarWavesState();
}

class _RingingAvatarWavesState extends State<RingingAvatarWaves>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2100),
  );
  late final AppLifecycleListener _lifecycle;
  bool _motion = false;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _foreground = state == AppLifecycleState.resumed;
        _updateAnimation();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion = !MediaQuery.disableAnimationsOf(context) &&
        !MediaQuery.accessibleNavigationOf(context) &&
        TickerMode.valuesOf(context).enabled;
    _updateAnimation();
  }

  void _updateAnimation() {
    if (_motion && _foreground) {
      if (!_progress.isAnimating) _progress.repeat();
    } else if (_progress.isAnimating) {
      _progress.stop();
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          left: -24,
          right: -24,
          top: -24,
          bottom: -24,
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _WavePainter(_progress, widget.colors, _motion),
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.progress, this.colors, this.motion)
      : super(repaint: motion ? progress : null);

  final Animation<double> progress;
  final List<Color> colors;
  final bool motion;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius =
        (size.shortestSide / 2 - 24).clamp(0.0, double.infinity).toDouble();
    if (radius <= 0) return;
    final paint = Paint()..style = PaintingStyle.stroke;
    if (!motion) {
      paint.color = colors.first.withValues(alpha: 0.38);
      paint.strokeWidth = 2;
      canvas.drawCircle(center, radius + 5, paint);
      paint.color = colors.last.withValues(alpha: 0.20);
      paint.strokeWidth = 1.5;
      canvas.drawCircle(center, radius + 13, paint);
      return;
    }
    for (var index = 0; index < 3; index++) {
      final t = (progress.value + index / 3) % 1;
      final spread = Curves.easeOutCubic.transform(t);
      // Fade in and out before the loop wraps, avoiding a visible reset.
      final envelope = (t * 7).clamp(0.0, 1.0) * (1 - t) * (1 - t);
      paint.shader = SweepGradient(
        colors: [
          for (final color in colors) color.withValues(alpha: 0.64 * envelope),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius + 20));
      paint.strokeWidth = 2.2 - t * 1.1;
      canvas.drawCircle(center, radius + 2 + 18 * spread, paint);
    }
  }

  @override
  bool shouldRepaint(_WavePainter oldDelegate) =>
      oldDelegate.motion != motion || oldDelegate.colors != colors;
}
