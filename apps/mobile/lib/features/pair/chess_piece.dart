import 'package:flutter/material.dart';

/// One solid silhouette per piece. Both sides use exactly the same drawing,
/// rather than relying on platform fonts with hollow white glyphs.
class ChessPiece extends StatelessWidget {
  const ChessPiece({super.key, required this.kind, required this.white});

  final String kind;
  final bool white;

  static const names = {
    'p': 'pawn',
    'n': 'knight',
    'b': 'bishop',
    'r': 'rook',
    'q': 'queen',
    'k': 'king',
  };

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
        widthFactor: 0.79,
        heightFactor: 0.79,
        child: CustomPaint(painter: _PiecePainter(kind, white)),
      );
}

class _PiecePainter extends CustomPainter {
  _PiecePainter(this.kind, this.white);

  final String kind;
  final bool white;

  static Path _outline(String kind) {
    final p = Path();
    switch (kind) {
      case 'p':
        p
          ..moveTo(12, 2.8)
          ..cubicTo(8, 2.8, 7, 8, 10, 10)
          ..lineTo(10, 12)
          ..quadraticBezierTo(9.4, 15.5, 6.8, 17)
          ..lineTo(17.2, 17)
          ..quadraticBezierTo(14.6, 15.5, 14, 12)
          ..lineTo(14, 10)
          ..cubicTo(17, 8, 16, 2.8, 12, 2.8)
          ..close();
      case 'n':
        p
          ..moveTo(17.8, 17)
          ..lineTo(9.5, 17)
          ..cubicTo(10, 15.1, 15.4, 13.2, 14.4, 9.6)
          ..lineTo(10.3, 12)
          ..lineTo(8.4, 11.8)
          ..lineTo(7, 13.2)
          ..lineTo(4.9, 11.5)
          ..lineTo(8.8, 6.6)
          ..lineTo(9.1, 2.5)
          ..lineTo(12.3, 4.8)
          ..cubicTo(17.4, 4.4, 20.1, 8.4, 17.8, 17)
          ..close();
      case 'b':
        p
          ..moveTo(11.8, 3.3)
          ..quadraticBezierTo(2.8, 11.7, 10.5, 13.5)
          ..quadraticBezierTo(9.5, 15.8, 7.2, 17)
          ..lineTo(16.8, 17)
          ..quadraticBezierTo(14.5, 15.8, 13.5, 13.5)
          ..quadraticBezierTo(19, 12.5, 15.5, 7.2)
          ..lineTo(12.8, 10.1)
          ..lineTo(11.7, 9.1)
          ..lineTo(14.6, 5.9)
          ..close()
          ..addOval(
              Rect.fromCircle(center: const Offset(12, 2.8), radius: 1.3));
      case 'r':
        p
          ..moveTo(5.3, 4)
          ..lineTo(8, 4)
          ..lineTo(8, 6.8)
          ..lineTo(10.6, 6.8)
          ..lineTo(10.6, 4)
          ..lineTo(13.4, 4)
          ..lineTo(13.4, 6.8)
          ..lineTo(16, 6.8)
          ..lineTo(16, 4)
          ..lineTo(18.7, 4)
          ..lineTo(18.7, 9)
          ..lineTo(15.9, 11.2)
          ..lineTo(16.6, 17)
          ..lineTo(7.4, 17)
          ..lineTo(8.1, 11.2)
          ..lineTo(5.3, 9)
          ..close();
      case 'q':
        p
          ..moveTo(4, 7)
          ..lineTo(8.4, 10)
          ..lineTo(9, 5)
          ..lineTo(12, 9)
          ..lineTo(15, 5)
          ..lineTo(15.6, 10)
          ..lineTo(20, 7)
          ..lineTo(16.6, 17)
          ..lineTo(7.4, 17)
          ..close();
        for (final point in const [
          Offset(4, 6.7),
          Offset(9, 4.7),
          Offset(15, 4.7),
          Offset(20, 6.7)
        ]) {
          p.addOval(Rect.fromCircle(center: point, radius: 1.15));
        }
      case 'k':
        p
          ..moveTo(11, 1.4)
          ..lineTo(13, 1.4)
          ..lineTo(13, 3.3)
          ..lineTo(15.5, 3.3)
          ..lineTo(15.5, 5.1)
          ..lineTo(13, 5.1)
          ..lineTo(13, 8.2)
          ..cubicTo(17, 5.1, 20.4, 8.5, 18.4, 12)
          ..lineTo(16.3, 17)
          ..lineTo(7.7, 17)
          ..lineTo(5.6, 12)
          ..cubicTo(3.6, 8.5, 7, 5.1, 11, 8.2)
          ..lineTo(11, 5.1)
          ..lineTo(8.5, 5.1)
          ..lineTo(8.5, 3.3)
          ..lineTo(11, 3.3)
          ..close();
    }
    return p
      ..addRRect(RRect.fromRectAndRadius(
        const Rect.fromLTRB(5, 18, 19, 22.1),
        const Radius.circular(1.4),
      ));
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final path = _outline(kind);
    canvas.drawPath(
        path,
        Paint()
          ..color = white ? const Color(0xFF3C2D59) : const Color(0xFFCEBFE6)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..strokeJoin = StrokeJoin.round);
    canvas.drawPath(
        path,
        Paint()
          ..color = white ? const Color(0xFFFFFAF4) : const Color(0xFF201735));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PiecePainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.white != white;
}
