import 'package:flutter/material.dart';

import 'pairzee_theme.dart';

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
            child: Image.asset(
              asset,
              fit: BoxFit.cover,
              alignment: alignment,
              excludeFromSemantics: true,
              errorBuilder: (_, error, stackTrace) => DecoratedBox(
                decoration: BoxDecoration(gradient: colors.activePillGrad),
                child: Icon(fallback, color: colors.activePillInk),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
