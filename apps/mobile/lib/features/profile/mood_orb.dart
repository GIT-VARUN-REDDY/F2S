import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/models.dart';
import '../../theme/pairzee_theme.dart';

class _OrbTheme {
  const _OrbTheme({
    required this.face,
    required this.light,
    required this.base,
    required this.dark,
    required this.caption,
  });
  final String face; // curious | happy | love | surprised | angry | sleepy
  final Color light;
  final Color base;
  final Color dark;
  final String caption;
}

const _defaultOrb = _OrbTheme(
  face: 'curious',
  light: Color(0xFFD5CEFF),
  base: Color(0xFF8170DF),
  dark: Color(0xFF3B286E),
  caption: 'Tap Mochi or pick a mood below',
);

const _moodOrbs = <String, _OrbTheme>{
  'chilling': _OrbTheme(face: 'curious', light: Color(0xFFD5CEFF), base: Color(0xFF8170DF), dark: Color(0xFF3B286E), caption: 'Just vibing right now.'),
  'play': _OrbTheme(face: 'happy', light: Color(0xFFFFF4A8), base: Color(0xFFEDBB51), dark: Color(0xFF986019), caption: 'Ready for a match!'),
  'chat': _OrbTheme(face: 'love', light: Color(0xFFFFD1E6), base: Color(0xFFEE82B4), dark: Color(0xFFA12B61), caption: 'Always down to talk.'),
  'watch': _OrbTheme(face: 'surprised', light: Color(0xFFC2FFEB), base: Color(0xFF58C9B1), dark: Color(0xFF176C68), caption: 'Pass the popcorn!'),
  'adventure': _OrbTheme(face: 'curious', light: Color(0xFFB8F3FF), base: Color(0xFF46E3D2), dark: Color(0xFF145E66), caption: 'Where are we going?'),
  'focus': _OrbTheme(face: 'angry', light: Color(0xFFFFC0A1), base: Color(0xFFEC664F), dark: Color(0xFF8A2724), caption: 'Locked in right now.'),
  'sleepy': _OrbTheme(face: 'sleepy', light: Color(0xFFE0DEF7), base: Color(0xFF9390B2), dark: Color(0xFF494760), caption: 'Five more minutes…'),
};

Color moodAccentColor(String? moodId) => (_moodOrbs[moodId] ?? _defaultOrb).base;

class MoodOrb extends StatefulWidget {
  const MoodOrb({super.key, required this.mood, required this.onCycle});
  final String? mood;
  final ValueChanged<String> onCycle;

  @override
  State<MoodOrb> createState() => _MoodOrbState();
}

class _MoodOrbState extends State<MoodOrb> with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(seconds: 5))..repeat();
  Offset _dragOffset = Offset.zero;
  Offset _downPos = Offset.zero;
  bool _squish = false;
  bool _blinking = false;
  Timer? _blinkTimer;

  @override
  void initState() {
    super.initState();
    _scheduleBlink();
  }

  void _scheduleBlink() {
    _blinkTimer?.cancel();
    _blinkTimer = Timer(const Duration(milliseconds: 3000), () {
      if (!mounted) return;
      setState(() => _blinking = true);
      Timer(const Duration(milliseconds: 130), () {
        if (!mounted) return;
        setState(() => _blinking = false);
        _scheduleBlink();
      });
    });
  }

  @override
  void dispose() {
    _blinkTimer?.cancel();
    _anim.dispose();
    super.dispose();
  }

  void _cycleNext() {
    HapticFeedback.selectionClick();
    final idx = widget.mood == null ? -1 : kMoods.indexWhere((m) => m.id == widget.mood);
    final next = kMoods[(idx + 1) % kMoods.length].id;
    widget.onCycle(next);
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final theme = (widget.mood != null ? _moodOrbs[widget.mood] : null) ?? _defaultOrb;

    return Column(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _cycleNext,
          onPanStart: (d) {
            _downPos = d.localPosition;
            setState(() => _squish = true);
          },
          onPanUpdate: (d) {
            setState(() {
              _dragOffset = Offset(
                (_dragOffset.dx + d.delta.dx).clamp(-44.0, 44.0),
                (_dragOffset.dy + d.delta.dy).clamp(-24.0, 24.0),
              );
            });
          },
          onPanEnd: (d) {
            final moved = _dragOffset.distance;
            setState(() {
              _dragOffset = Offset.zero;
              _squish = false;
            });
            if (moved < 8 && (d.localPosition - _downPos).distance < 10) {
              _cycleNext();
            }
          },
          child: SizedBox(
            height: 162,
            child: Stack(
              alignment: Alignment.center,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: 148,
                  height: 148,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [theme.base.withValues(alpha: 0.32), theme.base.withValues(alpha: 0.0)],
                    ),
                  ),
                ),
                RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: _anim,
                    builder: (_, __) {
                      final bob = math.sin(_anim.value * math.pi * 2) * 5.0;
                      return Transform.translate(
                        offset: Offset(_dragOffset.dx, _dragOffset.dy + bob),
                        child: AnimatedScale(
                          scale: _squish ? 0.94 : 1.0,
                          duration: const Duration(milliseconds: 90),
                          curve: Curves.easeOutCubic,
                          child: CustomPaint(
                            size: const Size(126, 126),
                            painter: _MochiPainter(
                              theme: theme,
                              look: Offset(_dragOffset.dx / 44.0, _dragOffset.dy / 24.0),
                              blinking: _blinking,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: theme.base.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: theme.base.withValues(alpha: 0.3)),
          ),
          child: Text(
            theme.caption,
            style: TextStyle(color: c.ink, fontSize: 12, fontWeight: FontWeight.w700),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}

class _MochiPainter extends CustomPainter {
  const _MochiPainter({required this.theme, required this.look, required this.blinking});
  final _OrbTheme theme;
  final Offset look;
  final bool blinking;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = size.width * 0.44;

    // Soft ambient shadow
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, size.height - 5), width: r * 1.4, height: 12),
      Paint()..color = theme.dark.withValues(alpha: 0.22),
    );

    // 3D Glass-jelly body
    final bodyPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.34, -0.38),
        radius: 0.96,
        colors: [theme.light, theme.base, theme.dark],
        stops: const [0.0, 0.56, 1.0],
      ).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: r));
    canvas.drawCircle(Offset(cx, cy), r, bodyPaint);

    // Subtle chromatic inner rim
    canvas.drawCircle(
      Offset(cx, cy),
      r - 1.2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = Colors.white.withValues(alpha: 0.35),
    );

    // Glossy top-left specular highlight
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx - r * 0.27, cy - r * 0.38), width: r * 0.54, height: r * 0.25),
      Paint()..color = Colors.white.withValues(alpha: 0.52),
    );
    canvas.drawCircle(
      Offset(cx + r * 0.16, cy - r * 0.44),
      3.4,
      Paint()..color = Colors.white.withValues(alpha: 0.45),
    );

    final faceCenter = Offset(cx + look.dx * 7, cy + 4 + look.dy * 5);
    final eyePaint = Paint()
      ..color = const Color(0xFF19122E)
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final fillEye = Paint()..color = const Color(0xFF19122E);

    final leftEye = Offset(faceCenter.dx - 16, faceCenter.dy - 6);
    final rightEye = Offset(faceCenter.dx + 16, faceCenter.dy - 6);

    if (blinking || theme.face == 'sleepy') {
      canvas.drawLine(leftEye + const Offset(-6, 0), leftEye + const Offset(6, 0), eyePaint);
      canvas.drawLine(rightEye + const Offset(-6, 0), rightEye + const Offset(6, 0), eyePaint);
    } else if (theme.face == 'happy') {
      canvas.drawArc(Rect.fromCenter(center: leftEye, width: 12, height: 10), math.pi, math.pi, false, eyePaint);
      canvas.drawArc(Rect.fromCenter(center: rightEye, width: 12, height: 10), math.pi, math.pi, false, eyePaint);
    } else {
      final eyeR = theme.face == 'surprised' ? 6.2 : 5.2;
      canvas.drawCircle(leftEye, eyeR, fillEye);
      canvas.drawCircle(rightEye, eyeR, fillEye);
      canvas.drawCircle(leftEye + const Offset(-1.6, -1.6), 1.9, Paint()..color = Colors.white);
      canvas.drawCircle(rightEye + const Offset(-1.6, -1.6), 1.9, Paint()..color = Colors.white);
      if (theme.face == 'love') {
        canvas.drawCircle(leftEye + const Offset(2.0, 2.0), 1.3, Paint()..color = const Color(0xFFFF88B5));
        canvas.drawCircle(rightEye + const Offset(2.0, 2.0), 1.3, Paint()..color = const Color(0xFFFF88B5));
      } else if (theme.face == 'angry') {
        canvas.drawLine(leftEye + const Offset(-7, -9), leftEye + const Offset(6, -5), eyePaint);
        canvas.drawLine(rightEye + const Offset(-6, -5), rightEye + const Offset(7, -9), eyePaint);
      }
    }

    // Cheek blush
    final blushColor = theme.face == 'love' ? const Color(0xFFFF4D8D).withValues(alpha: 0.48) : Colors.white.withValues(alpha: 0.28);
    canvas.drawOval(Rect.fromCenter(center: Offset(faceCenter.dx - 24, faceCenter.dy + 4), width: 12, height: 7), Paint()..color = blushColor);
    canvas.drawOval(Rect.fromCenter(center: Offset(faceCenter.dx + 24, faceCenter.dy + 4), width: 12, height: 7), Paint()..color = blushColor);

    // Mouth
    final mouthCenter = Offset(faceCenter.dx, faceCenter.dy + 8);
    if (theme.face == 'surprised') {
      canvas.drawCircle(mouthCenter, 4.5, eyePaint);
    } else if (theme.face == 'angry') {
      canvas.drawArc(Rect.fromCenter(center: mouthCenter + const Offset(0, 4), width: 14, height: 8), math.pi, math.pi, false, eyePaint);
    } else {
      canvas.drawArc(Rect.fromCenter(center: mouthCenter, width: 14, height: 10), 0, math.pi, false, eyePaint);
    }
  }

  @override
  bool shouldRepaint(_MochiPainter old) => old.theme != theme || old.look != look || old.blinking != blinking;
}
