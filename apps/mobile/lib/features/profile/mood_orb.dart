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
  final String face;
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
  'happy': _OrbTheme(
    face: 'happy',
    light: Color(0xFFFFF3AB),
    base: Color(0xFFF3C358),
    dark: Color(0xFF9D5D26),
    caption: 'A little sunshine today.',
  ),
  'sad': _OrbTheme(
    face: 'sad',
    light: Color(0xFFCEE8FF),
    base: Color(0xFF82AACF),
    dark: Color(0xFF345785),
    caption: 'It’s okay to have a low day.',
  ),
  'calm': _OrbTheme(
    face: 'calm',
    light: Color(0xFFD0FFF0),
    base: Color(0xFF7DCBB4),
    dark: Color(0xFF246D66),
    caption: 'Taking it one breath at a time.',
  ),
  'excited': _OrbTheme(
    face: 'surprised',
    light: Color(0xFFFFE3BC),
    base: Color(0xFFF5A475),
    dark: Color(0xFFA74930),
    caption: 'Something’s got me smiling!',
  ),
  'affectionate': _OrbTheme(
    face: 'love',
    light: Color(0xFFFFDFEF),
    base: Color(0xFFED92BB),
    dark: Color(0xFFAA3F73),
    caption: 'Feeling a little extra warmth.',
  ),
  'worried': _OrbTheme(
    face: 'worried',
    light: Color(0xFFE7D8FF),
    base: Color(0xFFA894D0),
    dark: Color(0xFF504079),
    caption: 'There’s a lot on my mind.',
  ),
  'tired': _OrbTheme(
    face: 'sleepy',
    light: Color(0xFFE0DEF7),
    base: Color(0xFF9D9BBE),
    dark: Color(0xFF494760),
    caption: 'Running low on energy.',
  ),
};

// Match older saved statuses to artwork without changing what the partner set.
_OrbTheme _orbThemeFor(String? mood) {
  final artwork = switch (mood) {
    'chilling' || 'watch' || 'focus' => 'calm',
    'play' || 'adventure' => 'excited',
    'chat' => 'happy',
    'sleepy' => 'tired',
    _ => mood,
  };
  return _moodOrbs[artwork] ?? _defaultOrb;
}

/// The partner's read-only Mochi, crossfading as live updates arrive.
class PartnerMoodOrb extends StatelessWidget {
  const PartnerMoodOrb({super.key, required this.mood});
  final String? mood;

  @override
  Widget build(BuildContext context) {
    final theme = _orbThemeFor(mood);
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: 30,
        child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 280),
          child: FittedBox(
            key: ValueKey(mood),
            child: CustomPaint(
              // Scale the complete expression, including its fixed-size details.
              size: const Size.square(126),
              painter: _MochiPainter(
                theme: theme,
                look: Offset.zero,
                blinking: false,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MoodOrb extends StatefulWidget {
  const MoodOrb({super.key, required this.mood, required this.onCycle});
  final String? mood;
  final ValueChanged<String>? onCycle;

  @override
  State<MoodOrb> createState() => _MoodOrbState();
}

class _MoodOrbState extends State<MoodOrb> with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 5),
  );
  Offset _dragOffset = Offset.zero;
  bool _squish = false;
  bool _blinking = false;
  bool _motion = false;
  Timer? _blinkTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motion = !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (motion == _motion) return;
    _motion = motion;
    if (_motion) {
      _anim.repeat();
      _scheduleBlink();
    } else {
      _anim.stop();
      _anim.value = 0;
      _blinkTimer?.cancel();
      _blinking = _squish = false;
      _dragOffset = Offset.zero;
    }
  }

  void _scheduleBlink() {
    _blinkTimer?.cancel();
    _blinkTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted || !_motion) return;
      setState(() => _blinking = true);
      _blinkTimer = Timer(const Duration(milliseconds: 130), () {
        if (!mounted || !_motion) return;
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
    final select = widget.onCycle;
    if (select == null) return;
    HapticFeedback.selectionClick();
    final idx = kMoods.indexWhere((m) => m.id == widget.mood);
    select(kMoods[(idx + 1) % kMoods.length].id);
  }

  void _release() => setState(() {
        _dragOffset = Offset.zero;
        _squish = false;
      });

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final theme = _orbThemeFor(widget.mood);
    final label = moodForId(widget.mood)?.label ?? 'No mood selected';
    final enabled = widget.onCycle != null;
    return Column(
      children: [
        Semantics(
          label: 'Mochi mood: $label',
          button: true,
          enabled: enabled,
          hint: enabled ? 'Choose the next mood' : null,
          onTap: enabled ? _cycleNext : null,
          child: InkWell(
            onTap: enabled ? _cycleNext : null,
            excludeFromSemantics: true,
            borderRadius: BorderRadius.circular(24),
            child: GestureDetector(
              excludeFromSemantics: true,
              behavior: HitTestBehavior.opaque,
              onPanStart:
                  _motion ? (_) => setState(() => _squish = true) : null,
              onPanUpdate: !_motion
                  ? null
                  : (d) {
                      setState(() {
                        _dragOffset = Offset(
                          (_dragOffset.dx + d.delta.dx).clamp(-30.0, 30.0),
                          (_dragOffset.dy + d.delta.dy).clamp(-20.0, 20.0),
                        );
                      });
                    },
              onPanEnd: _motion ? (_) => _release() : null,
              onPanCancel: _motion ? _release : null,
              child: SizedBox(
                height: 158,
                width: 192,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    AnimatedContainer(
                      duration: _motion
                          ? const Duration(milliseconds: 250)
                          : Duration.zero,
                      width: 148,
                      height: 148,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          colors: [
                            theme.base.withValues(alpha: 0.32),
                            theme.base.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                    ),
                    RepaintBoundary(
                      child: AnimatedBuilder(
                        animation: _anim,
                        builder: (_, __) {
                          final bob = math.sin(_anim.value * math.pi * 2) * 4.0;
                          return Transform.translate(
                            offset: Offset(
                              _dragOffset.dx,
                              _dragOffset.dy + bob,
                            ),
                            child: AnimatedScale(
                              scale: _squish ? 0.95 : 1.0,
                              duration: _motion
                                  ? const Duration(milliseconds: 120)
                                  : Duration.zero,
                              curve: Curves.easeOutCubic,
                              child: AnimatedSwitcher(
                                duration: _motion
                                    ? const Duration(milliseconds: 240)
                                    : Duration.zero,
                                child: CustomPaint(
                                  key: ValueKey(theme),
                                  size: const Size(126, 126),
                                  painter: _MochiPainter(
                                    theme: theme,
                                    look: Offset(
                                      _dragOffset.dx / 30.0,
                                      _dragOffset.dy / 20.0,
                                    ),
                                    blinking: _blinking,
                                  ),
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
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: theme.base.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: theme.base.withValues(alpha: 0.3)),
          ),
          child: Text(
            theme.caption,
            style: TextStyle(
              color: c.ink,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }
}

class _MochiPainter extends CustomPainter {
  const _MochiPainter({
    required this.theme,
    required this.look,
    required this.blinking,
  });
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
      Rect.fromCenter(
        center: Offset(cx, size.height - 5),
        width: r * 1.4,
        height: 12,
      ),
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
      Rect.fromCenter(
        center: Offset(cx - r * 0.27, cy - r * 0.38),
        width: r * 0.54,
        height: r * 0.25,
      ),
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

    if (blinking || theme.face == 'sleepy' || theme.face == 'calm') {
      canvas.drawLine(
        leftEye + const Offset(-6, 0),
        leftEye + const Offset(6, 0),
        eyePaint,
      );
      canvas.drawLine(
        rightEye + const Offset(-6, 0),
        rightEye + const Offset(6, 0),
        eyePaint,
      );
    } else if (theme.face == 'happy') {
      canvas.drawArc(
        Rect.fromCenter(center: leftEye, width: 12, height: 10),
        math.pi,
        math.pi,
        false,
        eyePaint,
      );
      canvas.drawArc(
        Rect.fromCenter(center: rightEye, width: 12, height: 10),
        math.pi,
        math.pi,
        false,
        eyePaint,
      );
    } else {
      final eyeR = theme.face == 'surprised' ? 6.2 : 5.2;
      canvas.drawCircle(leftEye, eyeR, fillEye);
      canvas.drawCircle(rightEye, eyeR, fillEye);
      canvas.drawCircle(
        leftEye + const Offset(-1.6, -1.6),
        1.9,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        rightEye + const Offset(-1.6, -1.6),
        1.9,
        Paint()..color = Colors.white,
      );
      if (theme.face == 'love') {
        canvas.drawCircle(
          leftEye + const Offset(2.0, 2.0),
          1.3,
          Paint()..color = const Color(0xFFFF88B5),
        );
        canvas.drawCircle(
          rightEye + const Offset(2.0, 2.0),
          1.3,
          Paint()..color = const Color(0xFFFF88B5),
        );
      } else if (theme.face == 'sad' || theme.face == 'worried') {
        canvas.drawLine(
          leftEye + const Offset(-7, -7),
          leftEye + const Offset(5, -11),
          eyePaint,
        );
        canvas.drawLine(
          rightEye + const Offset(-5, -11),
          rightEye + const Offset(7, -7),
          eyePaint,
        );
      }
    }

    // Cheek blush
    final blushColor = theme.face == 'love'
        ? const Color(0xFFFF4D8D).withValues(alpha: 0.48)
        : Colors.white.withValues(alpha: 0.28);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(faceCenter.dx - 24, faceCenter.dy + 4),
        width: 12,
        height: 7,
      ),
      Paint()..color = blushColor,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(faceCenter.dx + 24, faceCenter.dy + 4),
        width: 12,
        height: 7,
      ),
      Paint()..color = blushColor,
    );

    // Mouth
    final mouthCenter = Offset(faceCenter.dx, faceCenter.dy + 8);
    if (theme.face == 'surprised') {
      canvas.drawCircle(mouthCenter, 4.5, eyePaint);
    } else if (theme.face == 'worried') {
      canvas.drawPath(
        Path()
          ..moveTo(mouthCenter.dx - 6, mouthCenter.dy + 1)
          ..quadraticBezierTo(
            mouthCenter.dx - 3,
            mouthCenter.dy - 4,
            mouthCenter.dx,
            mouthCenter.dy,
          )
          ..quadraticBezierTo(
            mouthCenter.dx + 3,
            mouthCenter.dy + 4,
            mouthCenter.dx + 6,
            mouthCenter.dy - 1,
          ),
        eyePaint,
      );
    } else if (theme.face == 'sad') {
      canvas.drawArc(
        Rect.fromCenter(
          center: mouthCenter + const Offset(0, 4),
          width: 14,
          height: 8,
        ),
        math.pi,
        math.pi,
        false,
        eyePaint,
      );
    } else {
      canvas.drawArc(
        Rect.fromCenter(center: mouthCenter, width: 14, height: 10),
        0,
        math.pi,
        false,
        eyePaint,
      );
    }
  }

  @override
  bool shouldRepaint(_MochiPainter old) =>
      old.theme != theme || old.look != look || old.blinking != blinking;
}
