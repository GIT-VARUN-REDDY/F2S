import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Paints contours and bright specular edges without blurring an entire screen.
class RoseglassArt extends CustomPainter {
  const RoseglassArt({required this.dark, this.focused = false});
  final bool dark;
  final bool focused;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final w = size.width;
    final h = size.height;
    final scale = focused ? math.min(w, h * 2.8) : math.max(w, h);
    final rose = dark ? const Color(0xFFB43B80) : const Color(0xFFF393BD);
    final violet = dark ? const Color(0xFF674ED7) : const Color(0xFFA58AFF);
    final pearl = dark ? const Color(0xFFE4A8FF) : const Color(0xFFFFFFFF);

    void glow(Offset at, double radius, Color color, double alpha) {
      final bounds = Rect.fromCircle(center: at, radius: radius);
      final p = Paint()
        ..shader = RadialGradient(colors: [
          color.withValues(alpha: alpha),
          color.withValues(alpha: 0),
        ]).createShader(bounds);
      canvas.drawCircle(at, radius, p);
    }

    canvas.save();
    canvas.clipRect(rect);
    glow(Offset(w * .10, h * .26), scale * .64, rose, focused ? .73 : .36);
    glow(Offset(w * .89, h * .37), scale * .62, violet, focused ? .68 : .29);
    glow(Offset(w * .42, h * .75), scale * .42, pearl, focused ? .27 : .17);

    final contours = [
      Path()
        ..moveTo(-w * .25, h * .31)
        ..cubicTo(w * .23, h * -.30, w * .52, h * .72, w * 1.20, h * .07)
        ..cubicTo(w * 1.00, h * .47, w * .42, h * .88, -w * .25, h * .50)
        ..close(),
      Path()
        ..moveTo(-w * .22, h * 1.02)
        ..cubicTo(w * .19, h * .55, w * .42, h * .99, w * 1.15, h * .50)
        ..lineTo(w * 1.12, h * .64)
        ..cubicTo(w * .57, h * 1.17, w * .25, h * .70, -w * .22, h * 1.19)
        ..close(),
    ];
    for (final contour in contours) {
      canvas.drawPath(
        contour,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              pearl.withValues(alpha: focused ? .22 : .05),
              rose.withValues(alpha: focused ? .045 : .024),
              violet.withValues(alpha: focused ? .15 : .07),
            ],
          ).createShader(rect),
      );
      canvas.drawPath(
        contour,
        Paint()
          ..strokeWidth = focused ? .85 : 1.15
          ..style = PaintingStyle.stroke
          ..shader = LinearGradient(colors: [
            Colors.transparent,
            pearl.withValues(alpha: focused ? .69 : .33),
            violet.withValues(alpha: focused ? .29 : .16),
            Colors.transparent,
          ]).createShader(rect),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant RoseglassArt oldDelegate) =>
      dark != oldDelegate.dark || focused != oldDelegate.focused;
}

/// Reflective edge used on buttons, floating navigation and glass panes.
class RoseglassRim extends CustomPainter {
  const RoseglassRim(
      {required this.radius, required this.dark, this.bright = false});
  final double radius;
  final bool dark;
  final bool bright;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final shell =
        RRect.fromRectAndRadius(rect.deflate(.72), Radius.circular(radius));
    canvas.drawRRect(
        shell,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = bright ? 1.55 : 1.10
          ..shader = LinearGradient(
            begin: const Alignment(-.78, -1),
            end: const Alignment(.79, 1),
            stops: const [0, .27, .52, .80, 1],
            colors: [
              Colors.white.withValues(alpha: bright ? .92 : (dark ? .59 : .84)),
              Colors.white.withValues(alpha: dark ? .28 : .62),
              (dark ? const Color(0xFFDA90EB) : const Color(0xFFBD71B7))
                  .withValues(alpha: .23),
              const Color(0xFFB79AFF).withValues(alpha: dark ? .61 : .48),
              Colors.white.withValues(alpha: bright ? .87 : .62),
            ],
          ).createShader(rect));
    // A narrow internal reflection concentrated at opposing corners. Keep
    // the center clear; broad white overlays make text look like fog.
    if (size.shortestSide > 32) {
      final bevel = RRect.fromRectAndRadius(
        rect.deflate(2.25),
        Radius.circular(math.max(1, radius - 1.4)),
      );
      canvas.drawRRect(
        bevel,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .72
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            stops: const [0, .30, .72, 1],
            colors: [
              Colors.white.withValues(alpha: bright ? .52 : .37),
              Colors.transparent,
              Colors.transparent,
              const Color(0xFFC3A6FF).withValues(alpha: bright ? .60 : .43),
            ],
          ).createShader(rect),
      );
    }
    final glint = Path()
      ..moveTo(size.width * .18, 1.3)
      ..quadraticBezierTo(size.width * .37, .85, size.width * .63, 1.3);
    canvas.drawPath(
      glint,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = bright ? 1.35 : .86
        ..shader = LinearGradient(
          colors: [
            Colors.transparent,
            Colors.white.withValues(alpha: bright ? .97 : .60),
            Colors.transparent,
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant RoseglassRim oldDelegate) =>
      radius != oldDelegate.radius ||
      dark != oldDelegate.dark ||
      bright != oldDelegate.bright;
}
