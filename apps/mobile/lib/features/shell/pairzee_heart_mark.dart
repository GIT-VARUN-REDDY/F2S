import 'package:flutter/material.dart';

/// Two Worlds: two interlinked people, one shared space.
/// The legacy widget name is retained for callers and test compatibility.
class PairzeeHeartMark extends StatelessWidget {
  const PairzeeHeartMark({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: const CustomPaint(painter: _TwoWorldsPainter()),
  );
}

class _TwoWorldsPainter extends CustomPainter {
  const _TwoWorldsPainter();

  static const _blue = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment(0.6, 1),
    colors: [Color(0xFFC2D4FF), Color(0xFF91A4F7), Color(0xFF6860E9)],
    stops: [0, 0.53, 1],
  );
  static const _violet = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFEDC8FF), Color(0xFFBF8EFF), Color(0xFF8750E4)],
    stops: [0, 0.45, 1],
  );

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 256, size.height / 256);
    final blue = Path()
      ..moveTo(64, 103)
      ..cubicTo(92, 66, 145, 42, 188, 51)
      ..cubicTo(222, 58, 242, 82, 235, 116)
      ..cubicTo(230, 145, 207, 166, 177, 182)
      ..cubicTo(198, 164, 206, 143, 191, 125)
      ..cubicTo(175, 107, 148, 98, 114, 94)
      ..cubicTo(96, 92, 79, 95, 64, 103)
      ..close();
    final violet = Path()
      ..moveTo(192, 153)
      ..cubicTo(164, 190, 111, 214, 68, 205)
      ..cubicTo(34, 198, 14, 174, 21, 140)
      ..cubicTo(26, 111, 49, 90, 79, 74)
      ..cubicTo(58, 92, 50, 113, 65, 131)
      ..cubicTo(81, 149, 108, 158, 142, 162)
      ..cubicTo(160, 164, 177, 161, 192, 153)
      ..close();
    canvas.drawPath(blue, Paint()..shader = _blue.createShader(blue.getBounds()));
    canvas.drawPath(violet, Paint()..shader = _violet.createShader(violet.getBounds()));
    final first = Rect.fromCircle(center: const Offset(66, 55), radius: 23);
    final second = Rect.fromCircle(center: const Offset(165, 137), radius: 20);
    canvas.drawOval(first, Paint()..shader = _blue.createShader(first));
    canvas.drawOval(second, Paint()..shader = _violet.createShader(second));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _TwoWorldsPainter oldDelegate) => false;
}
