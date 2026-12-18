import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Shared tactile wave for Material actions; paints only while a tap resolves.
class LiquidSplashFactory extends InteractiveInkFeatureFactory {
  const LiquidSplashFactory({this.dark = true});

  final bool dark;

  @override
  InteractiveInkFeature create({
    required MaterialInkController controller,
    required RenderBox referenceBox,
    required Offset position,
    required Color color,
    required TextDirection textDirection,
    bool containedInkWell = false,
    RectCallback? rectCallback,
    BorderRadius? borderRadius,
    ShapeBorder? customBorder,
    double? radius,
    VoidCallback? onRemoved,
  }) {
    if (WidgetsBinding
        .instance.platformDispatcher.accessibilityFeatures.disableAnimations) {
      return NoSplash.splashFactory.create(
        controller: controller,
        referenceBox: referenceBox,
        position: position,
        color: color,
        textDirection: textDirection,
        onRemoved: onRemoved,
      );
    }
    return _LiquidSplash(
      dark: dark,
      controller: controller,
      referenceBox: referenceBox,
      position: position,
      color: color,
      textDirection: textDirection,
      borderRadius: borderRadius,
      customBorder: customBorder,
      rectCallback: rectCallback,
      onRemoved: onRemoved,
    );
  }
}

class _LiquidSplash extends InteractiveInkFeature {
  _LiquidSplash({
    required super.controller,
    required super.referenceBox,
    required super.color,
    required this.position,
    required this.dark,
    required this.textDirection,
    this.borderRadius,
    super.customBorder,
    this.rectCallback,
    super.onRemoved,
  }) {
    _flow = AnimationController(
      vsync: controller.vsync,
      duration: const Duration(milliseconds: 330),
    )
      ..addListener(controller.markNeedsPaint)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) dispose();
      });
    controller.addInkFeature(this);
    _flow.forward();
  }

  final Offset position;
  final bool dark;
  final TextDirection textDirection;
  final BorderRadius? borderRadius;
  final RectCallback? rectCallback;
  late final AnimationController _flow;

  @override
  void cancel() => dispose();

  @override
  void paintFeature(Canvas canvas, Matrix4 transform) {
    final size = referenceBox.size;
    final clip = rectCallback ?? () => Offset.zero & size;
    final aspect = math.max(1.0, size.width / math.max(1, size.height));
    final radius = size.longestSide *
        (.035 + .68 * Curves.easeOutCubic.transform(_flow.value));
    final alpha = math.sin(math.pi * _flow.value);
    final crest = Color.alphaBlend(
      (dark ? const Color(0xFF9366B6) : Colors.white)
          .withValues(alpha: .45),
      color.withValues(alpha: 1),
    );
    final center = Offset.lerp(
      position,
      size.center(Offset.zero),
      .35 * _flow.value,
    )!;

    paintInkCircle(
      canvas: canvas,
      transform: transform,
      center: center,
      radius: radius,
      paint: Paint()
        ..shader = RadialGradient(
          colors: [
            color.withAlpha(0),
            color.withValues(alpha: .13 * alpha),
            crest.withValues(alpha: (dark ? .17 : .27) * alpha),
            crest.withAlpha(0),
          ],
          stops: const [.34, .65, .91, 1],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
      textDirection: textDirection,
      customBorder: customBorder,
      borderRadius: borderRadius ?? BorderRadius.circular(aspect > 2 ? 20 : 14),
      clipCallback: clip,
    );
  }

  @override
  void dispose() {
    _flow.dispose();
    super.dispose();
  }
}

/// A visible reflection on glass whose opaque fill would hide Material ink.
class GlassTouch extends StatefulWidget {
  const GlassTouch({super.key, required this.child, this.enabled = true});
  final Widget child;
  final bool enabled;

  @override
  State<GlassTouch> createState() => _GlassTouchState();
}

class _GlassTouchState extends State<GlassTouch>
    with SingleTickerProviderStateMixin {
  late final AnimationController _wave;
  Offset _origin = Offset.zero;

  @override
  void initState() {
    super.initState();
    _wave = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _wave.reset();
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.enabled && !MediaQuery.disableAnimationsOf(context);
    return Listener(
      onPointerDown: active
          ? (event) {
              _origin = event.localPosition;
              _wave.forward(from: 0);
            }
          : null,
      onPointerCancel: active ? (_) => _wave.reset() : null,
      child: CustomPaint(
        foregroundPainter: active
            ? _GlassWave(
                _wave,
                () => _origin,
                Theme.of(context).brightness == Brightness.dark,
              )
            : null,
        child: widget.child,
      ),
    );
  }
}

class _GlassWave extends CustomPainter {
  _GlassWave(this.flow, this.origin, this.dark) : super(repaint: flow);
  final Animation<double> flow;
  final Offset Function() origin;
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    final t = flow.value;
    if (size.isEmpty || t == 0 || t == 1) return;
    final rect = Offset.zero & size;
    final focus = Offset.lerp(origin(), size.center(Offset.zero), .32 * t)!;
    final radius = math.max(
      12.0,
      size.longestSide * (.02 + Curves.easeOutCubic.transform(t) * .69),
    );
    final alpha = math.sin(math.pi * t);
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(
        rect,
        Radius.circular(math.min(24, size.height * .48)),
      ),
    );
    canvas.drawCircle(
      focus,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            dark ? const Color(0x009468B2) : const Color(0x00E8CBFF),
            (dark ? const Color(0xFF9468B2) : const Color(0xFFE8CBFF))
                .withValues(alpha: .09 * alpha),
            (dark ? const Color(0xFFB487C3) : Colors.white)
                .withValues(alpha: (dark ? .22 : .47) * alpha),
            (dark ? const Color(0xFF976AB6) : const Color(0xFFE8BDFF))
                .withValues(alpha: .15 * alpha),
            dark ? const Color(0x00976AB6) : const Color(0x00E8BDFF),
          ],
          stops: const [.34, .67, .83, .94, 1],
        ).createShader(Rect.fromCircle(center: focus, radius: radius)),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GlassWave oldDelegate) =>
      dark != oldDelegate.dark;
}

/// Slightly stretches the same travelling pill, then lets it settle.
class LiquidPill extends StatefulWidget {
  const LiquidPill({super.key, required this.selection, required this.child});
  final Object selection;
  final Widget child;
  @override
  State<LiquidPill> createState() => _LiquidPillState();
}

class _LiquidPillState extends State<LiquidPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _glide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );

  @override
  void didUpdateWidget(covariant LiquidPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selection != widget.selection &&
        !MediaQuery.disableAnimationsOf(context)) {
      _glide.forward(from: 0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _glide.reset();
  }

  @override
  void dispose() {
    _glide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _glide,
        child: widget.child,
        builder: (_, child) {
          final stretch = math.sin(math.pi * _glide.value) * .065;
          return Transform.scale(
            scaleX: 1 + stretch,
            scaleY: 1 - stretch * .55,
            child: child,
          );
        },
      );
}
