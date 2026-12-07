import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

typedef RemoteAudioStats = Future<List<StatsReport>> Function();

/// Reads only inbound audio for the displayed partner. No audio is captured
/// here and no levels leave this widget.
class InboundVoiceLevel {
  final _last = <String, (double, double)>{};

  double read(List<StatsReport> reports) {
    var level = 0.0;
    final current = <String, (double, double)>{};
    for (final report in reports) {
      final stats = report.values;
      if (report.type != 'inbound-rtp' ||
          (stats['kind'] ?? stats['mediaType']) != 'audio') {
        continue;
      }
      var sample = _valid(stats['audioLevel']) ?? 0.0;
      final energy = _valid(stats['totalAudioEnergy']);
      final duration = _valid(stats['totalSamplesDuration']);
      if (energy != null && duration != null) {
        current[report.id] = (energy, duration);
        if (_last[report.id] case (final oldEnergy, final oldDuration)) {
          if (energy >= oldEnergy && duration > oldDuration) {
            sample = math.max(
              sample,
              math.sqrt((energy - oldEnergy) / (duration - oldDuration)),
            );
          } else if (energy == oldEnergy && duration == oldDuration) {
            // Ignore cached samples when packets stop arriving.
            sample = 0;
          }
        }
      }
      level = math.max(level, sample.clamp(0.0, 1.0));
    }
    _last
      ..clear()
      ..addAll(current);
    return level;
  }

  void reset() => _last.clear();

  static double? _valid(Object? value) {
    if (value is num && value.isFinite && value >= 0) {
      return value.toDouble();
    }
    return null;
  }
}

/// Paints a partner speech meter around the existing avatar without
/// invalidating or relaying out the avatar and call controls on each sample.
class RemoteVoiceRing extends StatefulWidget {
  const RemoteVoiceRing({
    super.key,
    required this.readStats,
    required this.colors,
    required this.child,
  });

  final RemoteAudioStats readStats;
  final List<Color> colors;
  final Widget child;

  @override
  State<RemoteVoiceRing> createState() => _RemoteVoiceRingState();
}

class _RemoteVoiceRingState extends State<RemoteVoiceRing> {
  final _meter = InboundVoiceLevel();
  final _level = ValueNotifier<double>(0);
  Timer? _timer;
  late final AppLifecycleListener _lifecycle;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state == AppLifecycleState.resumed) {
          _schedule();
        } else {
          _stop();
        }
      },
    );
    _schedule();
  }

  @override
  void didUpdateWidget(RemoteVoiceRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.readStats != oldWidget.readStats) {
      _stop();
      _schedule();
    }
  }

  void _schedule() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    _timer = Timer(const Duration(milliseconds: 100), _sample);
  }

  Future<void> _sample() async {
    final generation = _generation;
    var level = 0.0;
    try {
      final reports = await widget.readStats().timeout(
            const Duration(milliseconds: 800),
          );
      if (!mounted || _generation != generation) return;
      level = _meter.read(reports);
    } catch (_) {
      // A missing/stopped receiver is silent, never a fake animation.
    }
    if (!mounted || _generation != generation) return;
    _level.value = level < 0.008 ? 0 : math.sqrt(level);
    _schedule();
  }

  void _stop() {
    _generation++;
    _timer?.cancel();
    _meter.reset();
    _level.value = 0;
  }

  @override
  void dispose() {
    _stop();
    _lifecycle.dispose();
    _level.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            left: -16,
            right: -16,
            top: -16,
            bottom: -16,
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _SpeechPainter(
                    level: _level,
                    colors: widget.colors,
                    reducedMotion: MediaQuery.disableAnimationsOf(context) ||
                        MediaQuery.accessibleNavigationOf(context),
                  ),
                ),
              ),
            ),
          ),
          widget.child,
        ],
      );
}

class _SpeechPainter extends CustomPainter {
  _SpeechPainter({
    required this.level,
    required this.colors,
    required this.reducedMotion,
  }) : super(repaint: level);

  final ValueListenable<double> level;
  final List<Color> colors;
  final bool reducedMotion;

  @override
  void paint(Canvas canvas, Size size) {
    final amplitude = level.value;
    if (amplitude == 0) return;
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 12;
    final paint = Paint()
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke
      ..shader = SweepGradient(colors: colors).createShader(
        Rect.fromCircle(center: center, radius: radius),
      );
    if (reducedMotion) {
      canvas.drawCircle(center, radius, paint);
      return;
    }
    for (var i = 0; i < 36; i++) {
      final angle = i * 2 * math.pi / 36;
      final direction = Offset(math.cos(angle), math.sin(angle));
      final shape = 0.35 + 0.65 * math.pow(math.sin(angle * 3 + 0.6), 2);
      final height = 1.2 + (1 + 13 * amplitude) * shape;
      canvas.drawLine(
        center + direction * radius,
        center + direction * (radius + math.min(11, height)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SpeechPainter oldDelegate) =>
      level != oldDelegate.level ||
      reducedMotion != oldDelegate.reducedMotion ||
      colors != oldDelegate.colors;
}
