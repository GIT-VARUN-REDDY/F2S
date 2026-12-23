import '../features/shell/pairzee_heart_mark.dart';
import 'dart:math' as math;
import 'dart:ui' as ui show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/media_decode.dart';
import 'roseglass_art.dart';
import 'liquid_motion.dart';
import 'appearance_colors.dart';

export 'liquid_motion.dart' show GlassTouch, LiquidPill;
export 'roseglass_art.dart' show RoseglassArt, RoseglassRim;

/// Use the platform’s color glyph font for emoji-only labels.
const pairzeeEmojiStyle = TextStyle(
  fontFamily: 'Noto Color Emoji',
  fontFamilyFallback: ['Apple Color Emoji', 'Segoe UI Emoji'],
);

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
  final Color? customAccent;
  final Color? customSurface;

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
    this.customAccent,
    this.customSurface,
  });

  /// Cool periwinkle actions stay distinct from lilac selection states.
  LinearGradient get brandGrad => customAccent != null
      ? _personalAccentGradient
      : LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFFE3DBFF), Color(0xFFB8AEF2)]
              : const [Color(0xFFF0EEFF), Color(0xFFD6D4FC)],
        );

  /// Lavender identifies selected destinations in both modes.
  LinearGradient get activePillGrad => customAccent != null
      ? _personalAccentGradient
      : LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? [const Color(0xFF493750), const Color(0xFF231D30)]
            : const [Color(0xFFF3E9FF), Color(0xFFDBBDF5)],
      );

  /// A softly lit, low-contrast base for secondary controls without a stroke.
  LinearGradient get quietGlassGrad => customSurface != null
      ? LinearGradient(colors: [glassSolid, bg2], begin: Alignment.topLeft, end: Alignment.bottomRight)
      : LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? const [Color(0xFF303037), Color(0xFF18181C), Color(0xFF232329)]
            : const [Color(0xFFFCFDFF), Color(0xFFE9EBF4), Color(0xFFF4F3FA)],
        stops: const [0, .56, 1],
      );

  /// A quiet frosted surface, including for saved appearance templates.
  /// Highlights are painted into the glass, not added as white borders/shadows.
  LinearGradient get frostedSurfaceGrad {
    final base = customSurface ?? glassSolid;
    return LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      stops: const [0, .40, .76, 1],
      colors: isDark
        ? [
            Color.alphaBlend(Colors.white.withValues(alpha: .075), base),
            base.withValues(alpha: .88),
            Color.alphaBlend(Colors.black.withValues(alpha: .12), base),
            Color.alphaBlend(Colors.white.withValues(alpha: .035), base),
          ]
        : [
            Color.alphaBlend(Colors.white.withValues(alpha: .80), base).withValues(alpha: .91),
            base.withValues(alpha: .72),
            Color.alphaBlend(Colors.white.withValues(alpha: .32), base).withValues(alpha: .82),
            Color.alphaBlend(Colors.white.withValues(alpha: .52), base).withValues(alpha: .92),
          ],
    );
  }

  LinearGradient get _personalAccentGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [customAccent!, Color.lerp(customAccent, bg, .10)!],
  );

  Color get activePillInk => customAccent != null
      ? onAccent : isDark ? ink : const Color(0xFF43264F);

  // Destructive UI remains distinct through its stronger violet, icon,
  // explicit action labels and existing confirmation dialogs.
  Color get onDanger => isDark ? const Color(0xFF24143B) : Colors.white;
  Color get dangerContainer =>
      isDark ? const Color(0xFF3B2459) : const Color(0xFFEFE4FD);
  Color get onDangerContainer =>
      isDark ? const Color(0xFFF1E4FF) : const Color(0xFF3D215E);
  Color foregroundOn(Color background) => _readableInk(background, onAccent);

  static const dark = PairzeeColors(
    isDark: true,
    bg: Color(0xFF080809),
    bg2: Color(0xFF111114),
    ink: Color(0xFFF6F5FF),
    ink2: Color(0xC2F6F5FF),
    ink3: Color(0xAFF6F5FF),
    ink4: Color(0x57F6F5FF),
    tide: Color(0xFF75DEC9),
    ember: Color(0xFFC2AFFF),
    cross: Color(0xFFB19BFF),
    onAccent: Color(0xFF06141C),
    glass: Color(0x11FFFFFF),
    glass2: Color(0x1CFFFFFF),
    glass3: Color(0x2EFFFFFF),
    glassSolid: Color(0xFF19191D),
    edge: Color(0x2BFFFFFF),
    edgeStrong: Color(0x57FFFFFF),
    ok: Color(0xFF5FE3A1),
    warn: Color(0xFFFFC866),
    danger: Color(0xFFDFCBFF),
  );

  static const light = PairzeeColors(
    isDark: false,
    bg: Color(0xFFF4F5FA),
    bg2: Color(0xFFE9EBF4),
    ink: Color(0xFF222536),
    ink2: Color(0xFF414557),
    ink3: Color(0xFF555A70),
    ink4: Color(0x6615133A),
    tide: Color(0xFF0BB3A3),
    ember: Color(0xFF6444B8),
    cross: Color(0xFF6A55F5),
    onAccent: Color(0xFF43264F),
    glass: Color(0x8AFFFFFF),
    glass2: Color(0xB8FFFFFF),
    glass3: Color(0xE6FFFFFF),
    glassSolid: Colors.white,
    edge: Color(0xFFE1E4EE),
    edgeStrong: Color(0xFFC9CFDF),
    ok: Color(0xFF12A06A),
    warn: Color(0xFFB97700),
    danger: Color(0xFF57347F),
  );

  static PairzeeColors forAppearance(Brightness brightness, AppearancePalette appearance) {
    final isDark = brightness == Brightness.dark;
    final base = isDark ? dark : light;
    final customAccent = appearance.accent?.withAlpha(255);
    final customSurface = appearance.surface?.withAlpha(255);
    final tint = appearance.tintStrength.clamp(0.0, 1.0).toDouble();
    if (appearance.background == null && customAccent == null &&
        customSurface == null && appearance.text == null && tint == 1) {
      return base;
    }
    final neutral = isDark ? Colors.black : Colors.white;
    final color = Color.lerp(neutral, appearance.background?.withAlpha(255) ?? base.bg, tint)!;
    final secondary = Color.lerp(
      neutral,
      customSurface ?? (appearance.background != null
          ? Color.lerp(color, isDark ? Colors.white : const Color(0xFF8877BC), .08)!
          : base.bg2),
      tint,
    )!;
    final surface = customSurface == null ? base.glassSolid : secondary;
    final textBase = appearance.textBackground?.withAlpha(255) ??
        (customSurface != null ? surface : color);
    final newInk = appearance.text?.withAlpha(255) ??
        _readableInk(textBase, base.ink);
    final accent = customAccent ?? base.ember;
    final surfaceThin = customSurface == null ? base.glass : surface.withValues(alpha: .45);
    final surfaceMedium = customSurface == null ? base.glass2 : surface.withValues(alpha: .68);
    final surfaceThick = customSurface == null ? base.glass3 : surface.withValues(alpha: .86);
    return PairzeeColors(
      isDark: isDark, bg: color, bg2: secondary, ink: newInk,
      ink2: Color.lerp(newInk, textBase, .20)!,
      ink3: Color.lerp(newInk, textBase, .31)!,
      ink4: Color.lerp(newInk, textBase, .54)!,
      tide: base.tide, ember: accent, cross: customAccent ?? base.cross,
      onAccent: customAccent == null ? base.onAccent : _readableInk(accent, base.onAccent),
      glass: surfaceThin, glass2: surfaceMedium, glass3: surfaceThick,
      glassSolid: surface,
      edge: base.edge, edgeStrong: base.edgeStrong,
      ok: base.ok, warn: base.warn, danger: base.danger,
      customAccent: customAccent, customSurface: customSurface,
    );
  }

  static Color _readableInk(Color background, Color preferred) {
    final backgroundL = background.computeLuminance();
    final inkL = preferred.computeLuminance();
    final contrast = (math.max(backgroundL, inkL) + .05) /
        (math.min(backgroundL, inkL) + .05);
    if (contrast >= 4.5) return preferred;
    final blackContrast = (backgroundL + .05) / .05;
    final whiteContrast = 1.05 / (backgroundL + .05);
    return whiteContrast >= blackContrast ? Colors.white : Colors.black;
  }

  static PairzeeColors of(BuildContext context) {
    final theme = Theme.of(context);
    return forAppearance(theme.brightness,
        theme.extension<AppearancePalette>() ?? const AppearancePalette());
  }
}

TextTheme _withTextHighlight(TextTheme t, Color? highlight) {
  if (highlight == null) return t;
  TextStyle? style(TextStyle? value) => value?.copyWith(backgroundColor: highlight);
  return t.copyWith(
    displayLarge: style(t.displayLarge), displayMedium: style(t.displayMedium),
    displaySmall: style(t.displaySmall), headlineLarge: style(t.headlineLarge),
    headlineMedium: style(t.headlineMedium), headlineSmall: style(t.headlineSmall),
    titleLarge: style(t.titleLarge), titleMedium: style(t.titleMedium),
    titleSmall: style(t.titleSmall), bodyLarge: style(t.bodyLarge),
    bodyMedium: style(t.bodyMedium), bodySmall: style(t.bodySmall),
    labelLarge: style(t.labelLarge), labelMedium: style(t.labelMedium),
    labelSmall: style(t.labelSmall),
  );
}

ThemeData buildPairzeeTheme(
  Brightness brightness, {
  AppearancePalette appearance = const AppearancePalette(),
}) {
  final c = PairzeeColors.forAppearance(brightness, appearance);
  final base = ThemeData(
    brightness: brightness,
    useMaterial3: true,
    fontFamily: 'Roboto',
  );
  final bodyTheme = _withTextHighlight(
    base.textTheme.apply(bodyColor: c.ink, displayColor: c.ink),
    appearance.textBackground?.withAlpha(255),
  );
  final displayStyle = bodyTheme.titleLarge!.copyWith(
    color: c.ink,
    fontWeight: FontWeight.w800,
  );

  OutlineInputBorder fieldBorder(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );
  final restingFieldBorder = c.isDark ? c.edgeStrong : const Color(0xFFA389A7);
  final focusedFieldBorder = c.isDark ? c.cross : const Color(0xFF815488);

  return base.copyWith(
    extensions: <ThemeExtension<dynamic>>[appearance],
    canvasColor: c.bg,
    shadowColor: Colors.transparent,
    scaffoldBackgroundColor: c.bg,
    splashFactory: LiquidSplashFactory(dark: c.isDark),
    colorScheme: ColorScheme(
      brightness: brightness,
      primary: c.ember,
      onPrimary: c.foregroundOn(c.ember),
      secondary: c.cross,
      onSecondary: c.foregroundOn(c.cross),
      tertiary: c.tide,
      onTertiary: c.foregroundOn(c.tide),
      error: c.danger,
      onError: c.onDanger,
      errorContainer: c.dangerContainer,
      onErrorContainer: c.onDangerContainer,
      surface: c.bg2,
      onSurface: c.ink,
      shadow: c.isDark ? Colors.transparent : base.colorScheme.shadow,
    ),
    textTheme: bodyTheme.copyWith(
      displayLarge: displayStyle.copyWith(
        fontSize: 36,
        height: 1.05,
        letterSpacing: -1.6,
      ),
      headlineLarge: displayStyle.copyWith(
        fontSize: 29,
        height: 1.12,
        letterSpacing: -0.8,
      ),
      headlineMedium: displayStyle.copyWith(
        fontSize: 22,
        height: 1.12,
        letterSpacing: -0.5,
      ),
      titleLarge: displayStyle.copyWith(
        fontSize: 18,
        height: 1.16,
        letterSpacing: -0.3,
      ),
      titleMedium: bodyTheme.titleMedium?.copyWith(
        fontWeight: FontWeight.w700,
        color: c.ink,
      ),
      bodyLarge: bodyTheme.bodyLarge?.copyWith(
        fontSize: 16,
        height: 1.48,
        color: c.ink,
      ),
      bodyMedium: bodyTheme.bodyMedium?.copyWith(
        fontSize: 14,
        height: 1.48,
        color: c.ink2,
      ),
      bodySmall: bodyTheme.bodySmall?.copyWith(fontSize: 12, color: c.ink3),
    ),
    chipTheme: base.chipTheme.copyWith(
      showCheckmark: false,
      elevation: 0,
      pressElevation: 0,
      shadowColor: Colors.transparent,
      selectedShadowColor: Colors.transparent,
      selectedColor: c.isDark
          ? c.ember.withValues(alpha: 0.16)
          : c.activePillGrad.colors.first,
      side: BorderSide.none,
      backgroundColor: c.quietGlassGrad.colors[1],
      disabledColor: c.glass,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
    ),
    filledButtonTheme: c.isDark
        ? base.filledButtonTheme
        : FilledButtonThemeData(
            style: ButtonStyle(
              foregroundColor: WidgetStateProperty.resolveWith(
                (states) =>
                    states.contains(WidgetState.disabled) ? c.ink3 : c.onAccent,
              ),
              backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
              backgroundBuilder: (context, states, child) => Ink(
                decoration: BoxDecoration(
                  color: states.contains(WidgetState.disabled) ? c.bg2 : null,
                  gradient: states.contains(WidgetState.disabled)
                      ? null
                      : c.brandGrad,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: child,
              ),
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              ),
            ),
          ),
    iconButtonTheme: const IconButtonThemeData(
      style: ButtonStyle(
        side: WidgetStatePropertyAll(BorderSide.none),
        elevation: WidgetStatePropertyAll(0),
        shadowColor: WidgetStatePropertyAll(Colors.transparent),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.ink,
        disabledForegroundColor: c.ink4,
        backgroundColor: c.glass2,
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        textStyle: bodyTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.w600,
          fontSize: 14,
        ),
      ).copyWith(
        backgroundBuilder: (context, states, child) => Ink(
          decoration: BoxDecoration(
            color: states.contains(WidgetState.disabled) ? c.glass : null,
            gradient:
                states.contains(WidgetState.disabled) ? null : c.quietGlassGrad,
            borderRadius: BorderRadius.circular(18),
          ),
          child: child,
        ),
      ),
    ),
    switchTheme: SwitchThemeData(
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      thumbColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? c.foregroundOn(c.ember) : c.ink3,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? c.ember : c.glass3,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: c.isDark
          ? Colors.white.withValues(alpha: 0.08)
          : Colors.white.withValues(alpha: 0.78),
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
      elevation: c.isDark ? 0 : 16,
      shadowColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
      ),
      textStyle: TextStyle(
        color: c.ink,
        fontWeight: FontWeight.w600,
        fontSize: 14,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.glassSolid,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(26),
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
  const SpringTap({
    super.key,
    required this.child,
    this.onTap,
    this.enabled = true,
  });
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
    return Material(
      type: MaterialType.transparency,
      child: GlassTouch(
        enabled: tap != null,
        child: InkWell(
          splashFactory: NoSplash.splashFactory,
          canRequestFocus: tap != null,
          borderRadius: BorderRadius.circular(22),
          onTap: tap == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  tap();
                },
          onHighlightChanged: tap == null
              ? null
              : (pressed) {
                  if (_down != pressed) setState(() => _down = pressed);
                },
          child: AnimatedScale(
            scale: _down && tap != null && !reduceMotion ? 0.97 : 1,
            duration:
                reduceMotion ? Duration.zero : const Duration(milliseconds: 80),
            curve: const Cubic(0.22, 1, 0.36, 1),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Stable near-white / near-black background. Tint is applied to the
/// surface token, never by fading the app and its text.
class LiquidBackdrop extends StatelessWidget {
  const LiquidBackdrop({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  stops: const [0, .47, .70, 1],
                  colors: [c.bg, c.bg2, c.bg, c.bg2],
                ),
              ),
            ),
          ),
        ),
        // Preserve this element slot on theme changes: the call host lives here.
        child,
      ],
    );
  }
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
    this.showShadow = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool strong;
  final bool solid;
  final double blur;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final bool showShadow;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final br = BorderRadius.circular(radius);
    final core = solid || c.customSurface != null
        ? c.glassSolid
        : c.isDark
            ? const Color(0xE51A1A20)
            : Color(0xFFFFFFFF).withValues(alpha: strong ? .59 : .70);
    final colors = c.customSurface != null
        ? (c.isDark
            ? const [Color(0x147F7F7F), Color(0x18000000), Color(0x20000000), Color(0x10FFFFFF)]
            : const [Color(0x80FFFFFF), Color(0x18FFFFFF), Color(0x12000000), Color(0x50FFFFFF)])
        : c.isDark
        ? const [
            Color(0x277B7D93),
            Color(0x3B000000),
            Color(0x30000000),
            Color(0x257E7D8D),
          ]
        : const [
            Color(0xB0FFFFFF),
            Color(0x33F4F6FF),
            Color(0x33C9CFE1),
            Color(0x60FAFAFF),
          ];
    Widget content = CustomPaint(
      foregroundPainter: RoseglassRim(
        radius: radius,
        dark: c.isDark,
        bright: strong,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: br,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            stops: const [0, .31, .86, 1],
            colors: colors
                .map((stop) => Color.alphaBlend(stop, core))
                .toList(growable: false),
          ),
        ),
        child: Padding(
          padding: padding,
          child: Material(type: MaterialType.transparency, child: child),
        ),
      ),
    );
    if (blur > 0 && !solid) {
      // Real blur is intentionally bounded to small, opted-in glass chrome.
      final sigma = blur.clamp(0.0, 12.0);
      content = ClipRRect(
        borderRadius: br,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: content,
        ),
      );
    }

    if (onTap != null) {
      content = SpringTap(onTap: onTap, child: content);
    }

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: br,
        boxShadow: [
          if (c.isDark && showShadow)
            BoxShadow(
              color: const Color(0x33000000),
              blurRadius: strong ? 19 : 11,
              offset: Offset(0, strong ? 9 : 5),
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
          ? IconButton.filledTonal(
              icon: icon,
              onPressed: onPressed,
              tooltip: tooltip,
            )
          : IconButton.filled(
              icon: icon,
              onPressed: onPressed,
              tooltip: tooltip,
            );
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
        child: CustomPaint(
          foregroundPainter: RoseglassRim(
            radius: 18,
            dark: c.isDark,
            bright: true,
          ),
          child: Container(
            height: height,
            decoration: BoxDecoration(
              gradient: c.brandGrad,
              borderRadius: BorderRadius.circular(18),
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
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 160),
        curve: const Cubic(0.22, 1, 0.36, 1),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          gradient: selected ? c.activePillGrad : c.quietGlassGrad,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? c.activePillInk : c.ink2,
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

class _PairzeeDotLoaderState extends State<PairzeeDotLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1050),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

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
    final colorB =
        widget.compact ? c.onAccent.withValues(alpha: 0.72) : c.ember;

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
                          if (!c.isDark)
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
              children: aFront
                  ? [dot(xB, zB, colorB), dot(xA, zA, colorA)]
                  : [dot(xA, zA, colorA), dot(xB, zB, colorB)],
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
        Text(
          widget.label!,
          style: TextStyle(
            color: c.ink3,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/// Smooth pulsing skeleton loader for Discover / Profile / Pair Space.
class ShimmerBox extends StatefulWidget {
  const ShimmerBox({
    super.key,
    this.height = 120,
    this.width = double.infinity,
    this.radius = 24,
  });
  final double height;
  final double width;
  final double radius;

  @override
  State<ShimmerBox> createState() => _ShimmerBoxState();
}

class _ShimmerBoxState extends State<ShimmerBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !PairzeeColors.of(context).isDark) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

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
                    errorBuilder: (_, __, ___) =>
                        _Initials(initials: initials, size: size),
                  )
                : _Initials(
                    initials: initials.isEmpty ? 'P' : initials,
                    size: size,
                  ),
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
                  boxShadow: !c.isDark && (isOnline ?? false)
                      ? [
                          BoxShadow(
                            color: c.ok.withValues(alpha: 0.45),
                            blurRadius: 8,
                          ),
                        ]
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
          child: PairzeeHeartMark(size: height),
        ),
        SizedBox(width: wordGap),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Pairzee',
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
          color: PairzeeColors.of(context).onAccent,
        ),
      ),
    );
  }
}
