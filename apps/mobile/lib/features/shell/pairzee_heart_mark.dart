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
      ..moveTo(16.2, 32.8)
      ..cubicTo(13.4, 29.3, 8.6, 24.1, 6.5, 19.6)
      ..cubicTo(3.3, 12.8, 7, 6.8, 13, 6.8)
      ..cubicTo(16.4, 6.8, 18.7, 8.7, 20, 11.5)
      ..cubicTo(21.3, 8.7, 23.6, 6.8, 27, 6.8)
      ..cubicTo(33, 6.8, 36.7, 12.8, 33.5, 19.6)
      ..cubicTo(31.4, 24.1, 27.1, 27, 22.7, 29.4);
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFD04CA6), Color(0xFFA34FE7), Color(0xFF6658E8)],
          stops: [0, 0.48, 1],
        ).createShader(const Rect.fromLTWH(0, 0, 40, 40))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HeartMarkPainter oldDelegate) => false;
}
