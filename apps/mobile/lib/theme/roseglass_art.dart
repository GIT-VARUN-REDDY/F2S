import 'dart:ui' as ui;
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
    final rose = dark ? const Color(0xFFB279A1) : const Color(0xFFE8D5F0);
    final violet = dark ? const Color(0xFF77738D) : const Color(0xFFC1C8DE);
    final pearl = dark ? const Color(0xFF818497) : const Color(0xFFFFFFFF);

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
    glow(Offset(w * .10, h * .26), scale * .64, rose,
        dark ? (focused ? .37 : .24) : (focused ? .73 : .36));
    glow(Offset(w * .89, h * .37), scale * .62, violet,
        dark ? (focused ? .32 : .20) : (focused ? .68 : .29));
    glow(Offset(w * .42, h * .75), scale * .42, pearl,
        dark ? (focused ? .13 : .07) : (focused ? .27 : .17));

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
            dark ? Colors.transparent : pearl.withAlpha(0),
            pearl.withValues(alpha: dark ? (focused ? .30 : .19) : (focused ? .69 : .33)),
            violet.withValues(alpha: focused ? .29 : .16),
            dark ? Colors.transparent : violet.withAlpha(0),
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
    // Broad, fading reflections rather than a continuous perimeter line.
    // Keep the middle clear for text and icon legibility.
    final top = Offset(size.width * .21, -size.height * .13);
    final low = Offset(size.width * .91, size.height * 1.12);
    // Raw gradient stops interpolate RGB as well as alpha. A light glint
    // must fade to clear white, not clear black, to avoid a smoky halo.
    // Dark surfaces get a restrained silver edge, not an opaque-looking white
    // halo. Keep both ends of each gradient in the same hue.
    final upperTint = dark ? const Color(0xFFB7BACD) : Colors.white;
    final lowerTint = dark ? const Color(0xFFA8A4BB) : Colors.white;
    final upperStrength = dark ? (bright ? .10 : .043) : (bright ? .36 : .27);
    final lowerStrength = dark ? (bright ? .065 : .041) : .18;
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.radial(
          top,
          size.height * .65,
          [
            upperTint.withValues(alpha: upperStrength),
            upperTint.withAlpha(0),
          ],
          const [0, 1],
        ),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.radial(
          low,
          size.height * .55,
          [
            lowerTint.withValues(alpha: lowerStrength),
            lowerTint.withAlpha(0),
          ],
          const [0, 1],
        ),
    );
    // A subpixel specular line stays on the surface; there is no halo outside.
    final rimRect = rect.deflate(.5);
    if (!rimRect.isEmpty) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rimRect, Radius.circular(math.max(0.0, radius - .5))),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .8
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              upperTint.withValues(alpha: dark ? (bright ? .12 : .079) : .88),
              upperTint.withValues(alpha: dark ? .035 : .27),
              lowerTint.withValues(alpha: dark ? (bright ? .11 : .071) : .77),
            ],
            stops: const [0, .62, 1],
          ).createShader(rect),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant RoseglassRim oldDelegate) =>
      radius != oldDelegate.radius ||
      dark != oldDelegate.dark ||
      bright != oldDelegate.bright;
}
