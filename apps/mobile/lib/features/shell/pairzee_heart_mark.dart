import 'package:flutter/material.dart';

/// A resolution-independent rendering of the open Pairzee heart.
class PairzeeHeartMark extends StatelessWidget {
  const PairzeeHeartMark({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: const CustomPaint(painter: _HeartMarkPainter()),
  );
}

class _HeartMarkPainter extends CustomPainter {
  const _HeartMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 40, size.height / 40);
    final path = Path()
      ..moveTo(16.7, 34.7)
      ..cubicTo(12.8, 29, 7.8, 22.5, 5.8, 18.4)
      ..cubicTo(1.8, 10.8, 7, 5.5, 13.4, 5.5)
      ..cubicTo(16.7, 5.5, 19.3, 7.8, 20.2, 11.1)
      ..cubicTo(21.6, 7.7, 24.3, 6.2, 27.6, 6.6)
      ..cubicTo(34.4, 7.3, 38.1, 13.8, 35.5, 20.1)
      ..cubicTo(33.4, 24.7, 26.9, 26.4, 21.4, 27.8);
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF284C1), Color(0xFFDA7CE8), Color(0xFFA278F6), Color(0xFF7669EE)],
          stops: [0.08, 0.37, 0.69, 1],
        ).createShader(const Rect.fromLTWH(0, 0, 40, 38))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.7
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HeartMarkPainter oldDelegate) => false;
}
