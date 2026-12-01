import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

class PairzeeColors {
  final bool isDark;
  final Color bg;
  final Color bg2;
  final Color ink;
  final Color ink2;
  final Color ink3;
  final Color ink4;
  final Color tide;
  final Color ember;
  final Color cross;
  final Color onAccent;
  final Color glass;
  final Color glass2;
  final Color glass3;
  final Color glassSolid;
  final Color edge;
  final Color edgeStrong;
  final Color ok;
  final Color warn;
  final Color danger;

  const PairzeeColors({
    required this.isDark,
    required this.bg,
    required this.bg2,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.ink4,
    required this.tide,
    required this.ember,
    required this.cross,
    required this.onAccent,
    required this.glass,
    required this.glass2,
    required this.glass3,
    required this.glassSolid,
    required this.edge,
    required this.edgeStrong,
    required this.ok,
    required this.warn,
    required this.danger,
  });

  /// Pure rose-pink → violet brand gradient (zero green).
  LinearGradient get brandGrad => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? const [Color(0xFFFF5E8E), Color(0xFFB56CFF), Color(0xFF7D6BFF)]
            : const [Color(0xFFEE4A73), Color(0xFFC252E8), Color(0xFF7B5CFF)],
        stops: const [0.0, 0.54, 1.0],
      );

  static const dark = PairzeeColors(
    isDark: true,
    bg: Color(0xFF0A0718),
    bg2: Color(0xFF150E2D),
    ink: Color(0xFFF9F5FF),
    ink2: Color(0xCCF9F5FF),
    ink3: Color(0x94F9F5FF),
    ink4: Color(0x5CF9F5FF),
    tide: Color(0xFFFF88B5),
    ember: Color(0xFFFF5E8E),
    cross: Color(0xFF9A86FF),
    onAccent: Colors.white,
    glass: Color(0x1C251C4A),
    glass2: Color(0x2B2F245C),
    glass3: Color(0x403D2F73),
    glassSolid: Color(0xF0171232),
    edge: Color(0x33FFFFFF),
    edgeStrong: Color(0x59FFFFFF),
    ok: Color(0xFF34D399),
    warn: Color(0xFFFFC866),
    danger: Color(0xFFFF4D6D),
  );

  static const light = PairzeeColors(
    isDark: false,
    bg: Color(0xFFFFF3F7),
    bg2: Color(0xFFFBE7F2),
    ink: Color(0xFF1D112B),
    ink2: Color(0xCC1D112B),
    ink3: Color(0x991D112B),
    ink4: Color(0x661D112B),
    tide: Color(0xFFFF7AA8),
    ember: Color(0xFFEE4A73),
    cross: Color(0xFF8B5CF6),
    onAccent: Colors.white,
    glass: Color(0xCCFFFFFF),
    glass2: Color(0xE6FFFFFF),
    glass3: Color(0xF5FFFFFF),
    glassSolid: Color(0xFAFFFFFF),
    edge: Color(0xFFFFFFFF),
    edgeStrong: Color(0x26EE4A73),
    ok: Color(0xFF10B981),
    warn: Color(0xFFD97706),
    danger: Color(0xFFE11D48),
  );

  static PairzeeColors of(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }
}

ThemeData buildPairzeeTheme(Brightness brightness) {
  final c = brightness == Brightness.dark ? PairzeeColors.dark : PairzeeColors.light;
  final base = brightness == Brightness.dark ? ThemeData.dark(useMaterial3: true) : ThemeData.light(useMaterial3: true);
  final bodyTheme = GoogleFonts.figtreeTextTheme(base.textTheme).apply(
    bodyColor: c.ink,
    displayColor: c.ink,
  );
  final displayStyle = GoogleFonts.bricolageGrotesque(color: c.ink, fontWeight: FontWeight.w700);

  return base.copyWith(
    scaffoldBackgroundColor: c.bg,
    splashFactory: InkSparkle.splashFactory,
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: c.ember,
      onPrimary: c.onAccent,
      secondary: c.cross,
      onSecondary: c.onAccent,
      tertiary: c.tide,
      onTertiary: c.onAccent,
      error: c.danger,
      onError: Colors.white,
      surface: c.bg2,
      onSurface: c.ink,
    ),
    textTheme: bodyTheme.copyWith(
      displayLarge: displayStyle.copyWith(fontSize: 36, height: 1.05, letterSpacing: -1.2),
      headlineLarge: displayStyle.copyWith(fontSize: 27, height: 1.08, letterSpacing: -0.8),
      headlineMedium: displayStyle.copyWith(fontSize: 22, height: 1.12, letterSpacing: -0.5),
      titleLarge: displayStyle.copyWith(fontSize: 18, height: 1.16, letterSpacing: -0.3),
      titleMedium: bodyTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: c.ink),
      bodyLarge: bodyTheme.bodyLarge?.copyWith(fontSize: 16, height: 1.48, color: c.ink),
      bodyMedium: bodyTheme.bodyMedium?.copyWith(fontSize: 14, height: 1.48, color: c.ink2),
      bodySmall: bodyTheme.bodySmall?.copyWith(fontSize: 12, color: c.ink3),
    ),
    chipTheme: base.chipTheme.copyWith(
      selectedColor: c.ember.withValues(alpha: 0.16),
      checkmarkColor: c.ember,
      side: BorderSide(color: c.isDark ? c.edge : c.edgeStrong),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? Colors.white : c.ink3),
      trackColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? c.ember : c.glass3),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.isDark ? c.bg.withValues(alpha: 0.55) : Colors.white.withValues(alpha: 0.88),
      hintStyle: TextStyle(color: c.ink3),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c.edge),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c.isDark ? c.edge : c.edgeStrong),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c.ember, width: 1.7),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.glassSolid,
      contentTextStyle: TextStyle(color: c.ink, fontWeight: FontWeight.w600),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}

/// Instant tactile scale-down wrapper for crisp, zero-lag button responses.
class SpringTap extends StatefulWidget {
  const SpringTap({super.key, required this.child, this.onTap, this.enabled = true});
  final Widget child;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  State<SpringTap> createState() => _SpringTapState();
}

class _SpringTapState extends State<SpringTap> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.enabled && widget.onTap != null ? (_) => setState(() => _down = true) : null,
      onTapUp: widget.enabled && widget.onTap != null
          ? (_) {
              setState(() => _down = false);
              HapticFeedback.selectionClick();
              widget.onTap?.call();
            }
          : null,
      onTapCancel: () {
        if (_down) setState(() => _down = false);
      },
      child: AnimatedScale(
        scale: _down ? 0.95 : 1.0,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

/// GPU-lightweight animated liquid rose/lavender backdrop echoing Pairzee's web studio canvas.
class LiquidBackdrop extends StatefulWidget {
  const LiquidBackdrop({super.key, required this.child});
  final Widget child;

  @override
  State<LiquidBackdrop> createState() => _LiquidBackdropState();
}

class _LiquidBackdropState extends State<LiquidBackdrop> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 20),
  )..repeat();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return Stack(
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _ctrl,
              builder: (_, __) => CustomPaint(
                isComplex: true,
                willChange: true,
                painter: _BackdropPainter(c: c, t: _ctrl.value * math.pi * 2),
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter({required this.c, required this.t});
  final PairzeeColors c;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final basePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [c.bg, c.bg2],
      ).createShader(rect);
    canvas.drawRect(rect, basePaint);

    void drawLobe(Offset center, double radius, Color color, double alpha) {
      final p = Paint()
        ..shader = RadialGradient(
          colors: [color.withValues(alpha: alpha), color.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, p);
    }

    final w = size.width;
    final h = size.height;
    final scale = c.isDark ? 0.92 : 1.0;

    drawLobe(
      Offset(w * (0.18 + 0.08 * math.sin(t)), h * (0.16 + 0.05 * math.cos(t))),
      w * 0.85,
      c.ember,
      (c.isDark ? 0.20 : 0.24) * scale,
    );
    drawLobe(
      Offset(w * (0.84 + 0.06 * math.cos(t * 0.85)), h * (0.28 + 0.06 * math.sin(t))),
      w * 0.78,
      c.cross,
      (c.isDark ? 0.22 : 0.16) * scale,
    );
    drawLobe(
      Offset(w * (0.45 + 0.08 * math.sin(t + 1.8)), h * (0.86 + 0.05 * math.cos(t))),
      w * 0.82,
      c.tide,
      (c.isDark ? 0.16 : 0.22) * scale,
    );

    // Subtle flowing wave ribbon matching the web strand motif.
    final path = Path();
    final yBase = h * 0.52;
    path.moveTo(0, yBase + math.sin(t) * 24);
    for (double x = 0; x <= w; x += w / 6) {
      final y = yBase + math.sin(t + (x / w) * math.pi * 2.2) * 34;
      path.lineTo(x, y);
    }
    final strandPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..shader = LinearGradient(
        colors: [
          c.ember.withValues(alpha: c.isDark ? 0.16 : 0.20),
          c.cross.withValues(alpha: c.isDark ? 0.18 : 0.18),
          c.tide.withValues(alpha: c.isDark ? 0.14 : 0.20),
        ],
      ).createShader(rect);
    canvas.drawPath(path, strandPaint);
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => old.t != t || old.c.isDark != c.isDark;
}

/// High-FPS frosted glass surface without expensive per-frame BackdropFilter GPU stalls.
class LiquidGlassCard extends StatelessWidget {
  const LiquidGlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.radius = 26,
    this.strong = false,
    this.solid = false,
    this.blur = 0,
    this.margin,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool strong;
  final bool solid;
  final double blur;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final bgColor = solid ? c.glassSolid : (strong ? c.glass2 : c.glass);
    final br = BorderRadius.circular(radius);

    Widget content = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: br,
        color: bgColor,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: c.isDark
              ? [
                  Colors.white.withValues(alpha: strong ? 0.13 : 0.09),
                  Colors.white.withValues(alpha: 0.02),
                  c.ember.withValues(alpha: 0.05),
                ]
              : [
                  Colors.white.withValues(alpha: 0.92),
                  Colors.white.withValues(alpha: 0.78),
                  const Color(0xFFFFEBF3).withValues(alpha: 0.85),
                ],
        ),
        border: Border.all(
          color: c.isDark ? c.edge : const Color(0xFFFFFFFF),
          width: 1.15,
        ),
      ),
      child: child,
    );

    if (onTap != null) {
      content = SpringTap(onTap: onTap, child: content);
    }

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: br,
        boxShadow: [
          BoxShadow(
            color: c.isDark ? Colors.black.withValues(alpha: 0.36) : c.ember.withValues(alpha: 0.11),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: content,
    );
  }
}

class PairzeeGradientButton extends StatelessWidget {
  const PairzeeGradientButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.icon,
    this.height = 50,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final disabled = onPressed == null || loading;
    return Opacity(
      opacity: disabled ? 0.55 : 1,
      child: SpringTap(
        enabled: !disabled,
        onTap: onPressed,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            gradient: c.brandGrad,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: c.ember.withValues(alpha: 0.36),
                blurRadius: 16,
                offset: const Offset(0, 7),
              ),
            ],
          ),
          child: Center(
            child: loading
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[
                        Icon(icon, size: 18, color: Colors.white),
                        const SizedBox(width: 8),
                      ],
                      Text(
                        label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Smooth pulsing skeleton loader for Discover / Profile / Pair Space.
class ShimmerBox extends StatefulWidget {
  const ShimmerBox({super.key, this.height = 120, this.width = double.infinity, this.radius = 24});
  final double height;
  final double width;
  final double radius;

  @override
  State<ShimmerBox> createState() => _ShimmerBoxState();
}

class _ShimmerBoxState extends State<ShimmerBox> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.radius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              c.glass.withValues(alpha: 0.35 + _c.value * 0.25),
              c.ember.withValues(alpha: 0.08 + _c.value * 0.12),
              c.glass2.withValues(alpha: 0.45 + _c.value * 0.2),
            ],
          ),
          border: Border.all(color: c.edge),
        ),
      ),
    );
  }
}

class AvatarBadge extends StatelessWidget {
  const AvatarBadge({
    super.key,
    required this.name,
    this.photoUrl,
    this.size = 44,
    this.isOnline,
    this.showPresence = false,
  });

  final String name;
  final String? photoUrl;
  final double size;
  final bool? isOnline;
  final bool showPresence;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s[0].toUpperCase())
        .join();
    final dotSize = math.max(10.0, size * 0.26);

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: c.brandGrad,
            ),
            clipBehavior: Clip.antiAlias,
            child: (photoUrl != null && photoUrl!.isNotEmpty)
                ? Image.network(photoUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => _Initials(initials: initials, size: size))
                : _Initials(initials: initials.isEmpty ? 'P' : initials, size: size),
          ),
          if (showPresence)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: dotSize,
                height: dotSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: (isOnline ?? false) ? c.ok : c.ink4,
                  boxShadow: (isOnline ?? false)
                      ? [BoxShadow(color: c.ok.withValues(alpha: 0.45), blurRadius: 8)]
                      : null,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Initials extends StatelessWidget {
  const _Initials({required this.initials, required this.size});
  final String initials;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        initials,
        style: TextStyle(
          fontSize: size * 0.38,
          fontWeight: FontWeight.w800,
          color: Colors.white,
        ),
      ),
    );
  }
}
