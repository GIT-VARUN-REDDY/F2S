import 'package:flutter/material.dart';

import 'pairzee_theme.dart';

/// Neutral treatment for bundled decorative art only: profile photos, emojis,
/// the brand mark, and live media must keep their original colors.
class PairzeeMonochromeArt extends StatelessWidget {
  const PairzeeMonochromeArt({super.key, required this.child});
  final Widget child;

  static const filter = ColorFilter.matrix(<double>[
    .2126, .7152, .0722, 0, 0,
    .2126, .7152, .0722, 0, 0,
    .2126, .7152, .0722, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context) => ColorFiltered(colorFilter: filter, child: child);
}

/// Decorative bundled art. Labels and interactions belong to the caller.
class PairzeeArtwork extends StatelessWidget {
  const PairzeeArtwork({
    super.key,
    required this.asset,
    required this.height,
    required this.fallback,
    this.radius = 16,
    this.alignment = Alignment.center,
    this.maxWidth = double.infinity,
  });

  final String asset;
  final double height, radius, maxWidth;
  final IconData fallback;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final colors = PairzeeColors.of(context);
    return ExcludeSemantics(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: SizedBox(
            width: double.infinity,
            height: height,
            child: PairzeeMonochromeArt(child: Image.asset(
              asset,
              fit: BoxFit.cover,
              alignment: alignment,
              excludeFromSemantics: true,
              errorBuilder: (_, error, stackTrace) => DecoratedBox(
                decoration: BoxDecoration(gradient: colors.activePillGrad),
                child: Icon(fallback, color: colors.activePillInk),
              ),
            )),
          ),
        ),
      ),
    );
  }
}
