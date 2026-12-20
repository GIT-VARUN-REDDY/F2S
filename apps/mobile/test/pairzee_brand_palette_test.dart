import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/theme/pairzee_templates.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

double contrast(Color first, Color second) {
  final a = first.computeLuminance();
  final b = second.computeLuminance();
  return (math.max(a, b) + .05) / (math.min(a, b) + .05);
}

void main() {
  for (final template in PairzeeTemplate.values) {
    for (final brightness in Brightness.values) {
      test('${template.title} ${brightness.name} uses readable non-red UI', () {
        final appearance = brightness == Brightness.dark
            ? template.appearance.dark
            : template.appearance.light;
        final scheme =
            buildPairzeeTheme(brightness, appearance: appearance).colorScheme;
        final colors = PairzeeColors.forAppearance(brightness, appearance);
        for (final (foreground, background) in [
          (scheme.onPrimary, scheme.primary),
          (scheme.onSecondary, scheme.secondary),
          (scheme.onError, scheme.error),
          (scheme.onErrorContainer, scheme.errorContainer),
          (scheme.error, colors.bg),
          (scheme.error, colors.glassSolid),
          (
            scheme.onError,
            Color.alphaBlend(const Color(0x14FFFFFF), scheme.error)
          ),
          (
            scheme.onError,
            Color.alphaBlend(const Color(0x242D194F), scheme.error)
          ),
        ]) {
          expect(contrast(foreground, background), greaterThanOrEqualTo(4.5));
        }
        expect(scheme.primary, isNot(scheme.error));
        for (final color in [scheme.primary, scheme.secondary, scheme.error]) {
          final hue = HSVColor.fromColor(color).hue;
          expect(hue, inInclusiveRange(140, 310));
        }
      });
    }
  }
}
