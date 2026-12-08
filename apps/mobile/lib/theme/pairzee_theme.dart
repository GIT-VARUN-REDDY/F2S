import 'dart:math' as math;
import 'dart:ui' as ui show PointMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/media_decode.dart';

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

  /// Primary light actions use the bottom navigation's exact gradient.
  LinearGradient get brandGrad => isDark
      ? LinearGradient(
          begin: const Alignment(-0.9, -0.7),
          end: const Alignment(0.9, 0.7),
          colors: [tide, cross, ember],
          stops: const [0.0, 0.52, 1.0],
        )
      : activePillGrad;

  /// Exact web light-mode active nav/tab gradient (shell.css:250).
  LinearGradient get activePillGrad => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? [const Color(0x38FFFFFF), const Color(0x24FFFFFF)]
            : const [Color(0xFFF4BEDE), Color(0xFFCDB9FA)],
      );

  Color get activePillInk => isDark ? ink : const Color(0xFF43264F);

  static const dark = PairzeeColors(
    isDark: true,
    bg: Color(0xFF090818),
    bg2: Color(0xFF100E2A),
    ink: Color(0xFFF6F5FF),
    ink2: Color(0xC2F6F5FF),
    ink3: Color(0x8FF6F5FF),
    ink4: Color(0x57F6F5FF),
    tide: Color(0xFF46E3D2),
    ember: Color(0xFFFF7E95),
    cross: Color(0xFF9A86FF),
    onAccent: Color(0xFF06141C),
    glass: Color(0x11FFFFFF),
    glass2: Color(0x1CFFFFFF),
    glass3: Color(0x2EFFFFFF),
    glassSolid: Color(0xE012102C),
    edge: Color(0x2BFFFFFF),
    edgeStrong: Color(0x57FFFFFF),
    ok: Color(0xFF5FE3A1),
    warn: Color(0xFFFFC866),
    danger: Color(0xFFFF6B86),
  );

  static const light = PairzeeColors(
    isDark: false,
    bg: Color(0xFFFCF9FC),
    bg2: Color(0xFFF7F0F7),
    ink: Color(0xFF281B32),
    ink2: Color(0xFF584460),
    ink3: Color(0xFF6D5874),
    ink4: Color(0x6615133A),
    tide: Color(0xFF0BB3A3),
    ember: Color(0xFFEE4A73),
    cross: Color(0xFF6A55F5),
    onAccent: Color(0xFF43264F),
    glass: Color(0x8AFFFFFF),
    glass2: Color(0xB8FFFFFF),
    glass3: Color(0xE6FFFFFF),
    glassSolid: Colors.white,
    edge: Color(0xFFEFE3EF),
    edgeStrong: Color(0xFFDECCDF),
    ok: Color(0xFF12A06A),
    warn: Color(0xFFB97700),
    danger: Color(0xFFD6264F),
  );

  static PairzeeColors of(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }
}

ThemeData buildPairzeeTheme(Brightness brightness) {
  final c = brightness == Brightness.dark ? PairzeeColors.dark : PairzeeColors.light;
  final base = ThemeData(brightness: brightness, useMaterial3: true, fontFamily: 'Roboto');
  final bodyTheme = base.textTheme.apply(
    bodyColor: c.ink,
    displayColor: c.ink,
  );
  final displayStyle = bodyTheme.titleLarge!.copyWith(color: c.ink, fontWeight: FontWeight.w800);

  OutlineInputBorder fieldBorder(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );
  final restingFieldBorder = c.isDark ? c.edgeStrong : const Color(0xFFA389A7);
  final focusedFieldBorder = c.isDark ? c.cross : const Color(0xFF815488);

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
      showCheckmark: false,
      selectedColor: c.isDark ? c.ember.withValues(alpha: 0.16) : c.activePillGrad.colors.first,
      side: BorderSide(color: c.edge),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
    ),
    filledButtonTheme: c.isDark
        ? base.filledButtonTheme
        : FilledButtonThemeData(
            style: ButtonStyle(
              foregroundColor: WidgetStateProperty.resolveWith((states) =>
                  states.contains(WidgetState.disabled) ? c.ink3 : c.onAccent),
              backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
              backgroundBuilder: (context, states, child) => Ink(
                decoration: BoxDecoration(
                  color: states.contains(WidgetState.disabled) ? c.bg2 : null,
                  gradient: states.contains(WidgetState.disabled) ? null : c.brandGrad,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: child,
              ),
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              ),
            ),
          ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.ink,
        backgroundColor: c.glass2,
        side: BorderSide(color: c.edge, width: 1.0),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        textStyle: bodyTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600, fontSize: 14),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? Colors.white : c.ink3),
      trackColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? c.ember : c.glass3),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.isDark ? Colors.white.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.78),
      hintStyle: TextStyle(color: c.ink3),
      labelStyle: TextStyle(color: c.ink2, fontWeight: FontWeight.w600),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: fieldBorder(restingFieldBorder),
      enabledBorder: fieldBorder(restingFieldBorder),
      focusedBorder: fieldBorder(focusedFieldBorder, 1.6),
      disabledBorder: fieldBorder(c.edge),
      errorBorder: fieldBorder(c.danger),
      focusedErrorBorder: fieldBorder(c.danger, 1.6),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.glassSolid,
      contentTextStyle: TextStyle(color: c.ink, fontWeight: FontWeight.w600),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.glassSolid,
      surfaceTintColor: Colors.transparent,
      elevation: 16,
      shadowColor: c.isDark ? const Color(0xC7020110) : const Color(0x40261E78),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: c.edge, width: 1.1),
      ),
      textStyle: TextStyle(color: c.ink, fontWeight: FontWeight.w600, fontSize: 14),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.glassSolid,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(26),
        side: BorderSide(color: c.edge, width: 1.1),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: c.isDark ? c.edge : c.edgeStrong,
      thickness: 0.8,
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
    final tap = widget.enabled ? widget.onTap : null;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: tap == null ? null : () {
        HapticFeedback.selectionClick();
        tap();
      },
      onTapDown: tap == null ? null : (_) => setState(() => _down = true),
      onTapUp: tap == null ? null : (_) => setState(() => _down = false),
      onTapCancel: () {
        if (_down) setState(() => _down = false);
      },
      child: AnimatedScale(
        scale: _down && !reduceMotion ? 0.96 : 1.0,
        duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 70),
        curve: const Cubic(0.22, 1, 0.36, 1),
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
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (!c.isDark || reduceMotion) {
      if (_ctrl.isAnimating) _ctrl.stop();
    } else if (!_ctrl.isAnimating) {
      _ctrl.repeat();
    }
    // Keep the content in the same element slot across theme changes.
    // Remounting the signed-in shell would dispose the live WebRTC call.
    return Stack(
      children: [
        Positioned.fill(
          child: c.isDark
              ? RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: reduceMotion
                        ? const AlwaysStoppedAnimation(0.0)
                        : _ctrl,
                    builder: (_, __) => CustomPaint(
                      isComplex: true,
                      willChange: !reduceMotion,
                      painter: _BackdropPainter(
                        c: c,
                        t: reduceMotion ? 0 : _ctrl.value * math.pi * 2,
                      ),
                    ),
                  ),
                )
              : ColoredBox(color: c.bg),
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

  static final List<Offset> _grainNorm = List<Offset>.generate(420, (i) {
    final a = ((i * 73856093) ^ (i * 19349663)) & 0xFFFF;
    final b = ((i * 83492791) ^ (i * 2971215073)) & 0xFFFF;
    return Offset((a % 1000) / 1000.0, (b % 1000) / 1000.0);
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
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
    final approach = 0.5 + 0.5 * math.sin(t);

    // Drifting studio aurora lobes (dark: cyan/violet/rose; light: pink/lavender/rose)
    final bandA = c.isDark ? const Color(0xFF46E3D2) : const Color(0xFFF6A5C7);
    final bandX = c.isDark ? const Color(0xFF9A86FF) : const Color(0xFFB8ACFF);
    final bandB = c.isDark ? const Color(0xFFFF7E95) : const Color(0xFFF7B4C6);

    drawLobe(
      Offset(w * (0.28 + 0.14 * approach), h * (0.30 + 0.08 * math.cos(t))),
      w * 0.72,
      bandA,
      c.isDark ? 0.22 : 0.28,
    );
    drawLobe(
      Offset(w * (0.72 - 0.14 * approach), h * (0.34 + 0.08 * math.sin(t))),
      w * 0.72,
      bandX,
      c.isDark ? 0.24 : 0.30,
    );
    drawLobe(
      Offset(w * (0.50 + 0.05 * math.sin(t * 0.6)), h * (0.58 + 0.06 * math.cos(t))),
      w * 0.78,
      bandB,
      (c.isDark ? 0.20 : 0.30) * (0.55 + 0.45 * approach),
    );
    drawLobe(
      Offset(w * (0.18 + 0.06 * math.sin(t + 1.4)), h * 0.88),
      w * 0.68,
      bandB,
      c.isDark ? 0.15 : 0.24,
    );

    // Subtle studio vignette
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: Alignment.center,
          radius: 1.05,
          colors: [Colors.transparent, c.bg.withValues(alpha: c.isDark ? 0.38 : 0.22)],
        ).createShader(rect),
    );

    // Subtle drifting film-grain micro-texture
    final driftX = math.sin(t * 0.5) * 6.0;
    final driftY = math.cos(t * 0.5) * 6.0;
    final pts = _grainNorm
        .map((n) => Offset(((n.dx * w + driftX) % w + w) % w, ((n.dy * h + driftY) % h + h) % h))
        .toList(growable: false);
    canvas.drawPoints(
      ui.PointMode.points,
      pts,
      Paint()
        ..color = c.isDark ? Colors.white.withValues(alpha: 0.045) : c.ink.withValues(alpha: 0.032)
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round,
    );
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
    final bgColor = !c.isDark || solid ? c.glassSolid : (strong ? c.glass2 : c.glass);
    final br = BorderRadius.circular(radius);

    Widget content = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: br,
        color: bgColor,
        gradient: c.isDark
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Colors.white.withValues(alpha: strong ? 0.16 : 0.14),
                  Colors.white.withValues(alpha: 0.02),
                  Colors.white.withValues(alpha: 0.08),
                ],
              )
            : null,
        border: Border.all(
          color: c.edge,
          width: 1.1,
        ),
      ),
      child: Material(type: MaterialType.transparency, child: child),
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
            color: c.isDark ? const Color(0xC7020110) : const Color(0x1143264F),
            blurRadius: c.isDark ? 24 : 14,
            offset: Offset(0, c.isDark ? 10 : 4),
          ),
        ],
      ),
      child: content,
    );
  }
}

/// A filled icon action uses the same light gradient as the navigation.
class PairzeeAccentIconButton extends StatelessWidget {
  const PairzeeAccentIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.tonal = false,
  });

  final Widget icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final bool tonal;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    if (c.isDark) {
      return tonal
          ? IconButton.filledTonal(icon: icon, onPressed: onPressed, tooltip: tooltip)
          : IconButton.filled(icon: icon, onPressed: onPressed, tooltip: tooltip);
    }
    return Material(
      type: MaterialType.transparency,
      child: Ink(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: onPressed == null ? null : c.brandGrad,
          color: onPressed == null ? c.bg2 : null,
        ),
        child: IconButton(
          onPressed: onPressed,
          tooltip: tooltip,
          style: IconButton.styleFrom(foregroundColor: c.onAccent),
          icon: icon,
        ),
      ),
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
            border: Border.all(color: Colors.white.withValues(alpha: c.isDark ? 0.34 : 0.65), width: 1.0),
            boxShadow: [
              BoxShadow(
                color: c.isDark ? c.cross.withValues(alpha: 0.48) : const Color(0x1743264F),
                blurRadius: c.isDark ? 20 : 8,
                offset: Offset(0, c.isDark ? 8 : 3),
              ),
            ],
          ),
          child: Center(
            child: loading
                ? const PairzeeDotLoader(compact: true)
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[
                        Icon(icon, size: 18, color: c.onAccent),
                        const SizedBox(width: 8),
                      ],
                      Text(
                        label,
                        style: TextStyle(
                          color: c.onAccent,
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

/// Web-parity pill chip matching `.chip` / `.chip.is-on` (ui.css):
/// frosted 3D glass when unselected, full brand gradient + dark ink when selected (no tick).
class PairzeeChip extends StatelessWidget {
  const PairzeeChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.fontSize = 13,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return SpringTap(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: const Cubic(0.22, 1, 0.36, 1),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: selected
              ? c.brandGrad
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: c.isDark
                      ? [Colors.white.withValues(alpha: 0.14), Colors.white.withValues(alpha: 0.04)]
                      : [Colors.white, Colors.white],
                ),
          border: Border.all(
            color: selected ? Colors.white.withValues(alpha: c.isDark ? 0.34 : 0.65) : c.edge,
            width: 1.0,
          ),
          boxShadow: [
            if (selected)
              BoxShadow(
                color: c.isDark ? c.cross.withValues(alpha: 0.42) : const Color(0x1243264F),
                blurRadius: c.isDark ? 14 : 7,
                offset: Offset(0, c.isDark ? 5 : 2),
              )
            else
              BoxShadow(
                color: c.isDark ? Colors.black.withValues(alpha: 0.28) : const Color(0x18261E78),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
          ],
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? c.onAccent : c.ink2,
          ),
        ),
      ),
    );
  }
}

/// Pairzee 4D 2-dot horizontal revolving loader matching web `.spinner` (ui.css).
class PairzeeDotLoader extends StatefulWidget {
  const PairzeeDotLoader({super.key, this.label, this.compact = false});
  final String? label;
  final bool compact;

  @override
  State<PairzeeDotLoader> createState() => _PairzeeDotLoaderState();
}

class _PairzeeDotLoaderState extends State<PairzeeDotLoader> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1050),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final w = widget.compact ? 36.0 : 52.0;
    final h = widget.compact ? 18.0 : 24.0;
    final dotSize = widget.compact ? 8.0 : 11.0;
    final travel = widget.compact ? 10.0 : 15.0;
    final colorA = widget.compact ? c.onAccent : c.tide;
    final colorB = widget.compact ? c.onAccent.withValues(alpha: 0.72) : c.ember;

    final dots = RepaintBoundary(
      child: SizedBox(
        width: w,
        height: h,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, __) {
            final angle = _c.value * math.pi * 2;
            final xA = math.sin(angle) * travel;
            final zA = math.cos(angle);
            final xB = -xA;
            final zB = -zA;

            Widget dot(double x, double z, Color color) {
              final scale = 0.82 + 0.34 * ((z + 1) * 0.5);
              final alpha = 0.65 + 0.35 * ((z + 1) * 0.5);
              return Transform.translate(
                offset: Offset(x, 0),
                child: Transform.scale(
                  scale: scale,
                  child: Opacity(
                    opacity: alpha,
                    child: Container(
                      width: dotSize,
                      height: dotSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: color,
                        boxShadow: [
                          BoxShadow(
                            color: color.withValues(alpha: 0.65),
                            blurRadius: widget.compact ? 6 : 10,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }

            final aFront = zA >= zB;
            return Stack(
              alignment: Alignment.center,
              children: aFront ? [dot(xB, zB, colorB), dot(xA, zA, colorA)] : [dot(xA, zA, colorA), dot(xB, zB, colorB)],
            );
          },
        ),
      ),
    );

    if (widget.label == null) return dots;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        dots,
        const SizedBox(height: 8),
        Text(widget.label!, style: TextStyle(color: c.ink3, fontSize: 13, fontWeight: FontWeight.w600)),
      ],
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
          color: c.isDark ? null : c.bg2,
          gradient: c.isDark
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    c.glass.withValues(alpha: 0.35 + _c.value * 0.25),
                    c.ember.withValues(alpha: 0.08 + _c.value * 0.12),
                    c.glass2.withValues(alpha: 0.45 + _c.value * 0.2),
                  ],
                )
              : null,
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
                ? Image.network(
                    photoUrl!,
                    fit: BoxFit.cover,
                    cacheWidth: mediaDecodeWidth(context, size * 1.25),
                    errorBuilder: (_, __, ___) => _Initials(initials: initials, size: size),
                  )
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

class PairzeeLogo extends StatelessWidget {
  const PairzeeLogo({
    super.key,
    this.height = 24,
    this.showSub = false,
    this.markOffset = Offset.zero,
    this.wordGap = 2,
  });
  final double height;
  final bool showSub;
  final Offset markOffset;
  final double wordGap;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Transform.translate(
          offset: markOffset,
          child: Image.asset(
            'assets/pairzee-mark.png',
            height: height,
            cacheWidth: mediaDecodeWidth(context, height),
            fit: BoxFit.contain,
            frameBuilder: (context, child, frame, synchronous) {
              if (synchronous || frame != null) return child;
              return SizedBox(
                width: height,
                height: height,
                child: Center(child: Text('P', style: TextStyle(
                  fontWeight: FontWeight.w800, color: c.ember, fontSize: height * 0.82,
                ))),
              );
            },
            errorBuilder: (_, __, ___) => Container(
              width: height,
              height: height,
              decoration: BoxDecoration(shape: BoxShape.circle, gradient: c.brandGrad),
              child: Center(
                child: Text('P', style: TextStyle(fontWeight: FontWeight.w800, color: Colors.white, fontSize: height * 0.56)),
              ),
            ),
          ),
        ),
        SizedBox(width: wordGap),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'airzee',
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontSize: height * 0.82,
                    letterSpacing: -0.6,
                    height: 1.0,
                  ),
            ),
            if (showSub)
              Text(
                'one real person',
                style: TextStyle(fontSize: 10, color: c.ink3, height: 1.1),
              ),
          ],
        ),
      ],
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
