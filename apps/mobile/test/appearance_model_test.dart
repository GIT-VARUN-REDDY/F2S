import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/theme/appearance_colors.dart';
import 'package:pairzee/theme/pairzee_theme.dart';
import 'package:pairzee/theme/pairzee_templates.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('default backgrounds are almost white pink and almost black', () {
    expect(buildPairzeeTheme(Brightness.light).scaffoldBackgroundColor,
        const Color(0xFFFFF6FA));
    expect(buildPairzeeTheme(Brightness.dark).scaffoldBackgroundColor,
        const Color(0xFF08070A));
  });

  test('tint strength reaches solid neutral without lowering text opacity', () {
    const palette = AppearancePalette(tintStrength: 0, background: Color(0xFF9944FF));
    final light = PairzeeColors.forAppearance(Brightness.light, palette);
    final dark = PairzeeColors.forAppearance(Brightness.dark, palette);
    expect(light.bg, Colors.white);
    expect(dark.bg, Colors.black);
    expect(light.ink.a, 1);
    expect(dark.ink.a, 1);
  });

  test('light and dark drafts round-trip independently with chat colors', () {
    final base = const PairzeeAppearance();
    final light = base.light.withColor(AppearanceField.background, const Color(0xFFEDF6FF))
        .withColor(AppearanceField.sentBubble, const Color(0xFF654080));
    final dark = base.dark.withColor(AppearanceField.receivedText, const Color(0xFFFFF0B4));
    final updated = base.withPalette(Brightness.light, light)
        .withPalette(Brightness.dark, dark);
    final decoded = PairzeeAppearance.decode(updated.encode());
    expect(decoded, updated);
    expect(decoded.light.receivedText, isNull);
    expect(decoded.dark.sentBubble, isNull);
    expect(decoded.light.withColor(AppearanceField.sentBubble, null).sentBubble, isNull);
    expect(PairzeeAppearance.decode('invalid'), base);
  });

  test('theme carries chat palette and app text background without changing the other mode', () {
    const palette = AppearancePalette(
      accent: Color(0xFF4C1460),
      text: Color(0xFF1F1F1F),
      textBackground: Color(0xFFF5EFFF),
      sentBubble: Color(0xFF653977),
    );
    final result = buildPairzeeTheme(Brightness.light, appearance: palette);
    expect(result.colorScheme.primary, palette.accent);
    expect(result.textTheme.bodyLarge?.backgroundColor, palette.textBackground);
    expect(result.extension<AppearancePalette>()?.sentBubble, palette.sentBubble);
    expect(buildPairzeeTheme(Brightness.dark).extension<AppearancePalette>()?.sentBubble, isNull);
  });

  test('AppState ignores retired custom colors and restores saved templates', () async {
    const legacy = PairzeeAppearance(
      dark: AppearancePalette(background: Color(0xFF101022)),
    );
    SharedPreferences.setMockInitialValues({
      PairzeeAppearance.preferenceKey: legacy.encode(),
    });
    final state = AppState();
    addTearDown(state.dispose);
    await state.boot();
    expect(state.appearance, PairzeeTemplate.rose.appearance);
    expect(await state.saveAppearance(legacy), isFalse);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(PairzeeTemplate.preferenceKey), isNull);
    const template = PairzeeTemplate.dusk;
    expect(await state.saveAppearance(template.appearance), isTrue);
    expect(state.appearance, template.appearance);
    expect(prefs.getString(PairzeeTemplate.preferenceKey), template.id);
    expect(prefs.getString(PairzeeAppearance.preferenceKey), legacy.encode());

    final reopened = AppState();
    addTearDown(reopened.dispose);
    await reopened.boot();
    expect(reopened.appearance, template.appearance);
  });
}
