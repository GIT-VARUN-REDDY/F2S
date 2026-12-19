import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/profile/profile_screen.dart';
import 'package:pairzee/theme/appearance_colors.dart';
import 'package:pairzee/theme/pairzee_templates.dart';
import 'package:pairzee/theme/pairzee_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Profile Settings previews and persists one whole-app template', (tester) async {
    SharedPreferences.setMockInitialValues({
      PairzeeAppearance.preferenceKey: const PairzeeAppearance(
        light: AppearancePalette(background: Color(0xff123456)),
      ).encode(),
    });
    final state = AppState()
      ..user = UserMe.fromJson({'id': 'fixture', 'name': 'Ari', 'onboarded': true});
    await tester.pumpWidget(MaterialApp(
      theme: buildPairzeeTheme(Brightness.light),
      home: Scaffold(body: ProfileScreen(appState: state)),
    ));
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Customize appearance'), findsNothing);
    expect(find.text('Customize PairSpace pills'), findsNothing);
    final entry = find.text('Theme templates');
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await tester.pumpAndSettle();

    final tide = find.byKey(const ValueKey('template-tide'));
    await tester.scrollUntilVisible(tide, 165);
    await Scrollable.ensureVisible(tester.element(tide), alignment: 0.2);
    await tester.pumpAndSettle();
    await tester.tap(tide);
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(PairzeeTemplate.preferenceKey), isNull);
    final dark = find.text('Dark preview');
    await tester.ensureVisible(dark);
    await tester.tap(dark);
    await tester.pumpAndSettle();
    final preview = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('theme-template-preview')),
    );
    expect((preview.decoration as BoxDecoration).color,
      PairzeeTemplate.tide.appearance.dark.background);

    await tester.tap(find.text('Apply template'));
    await tester.pumpAndSettle();
    expect(state.appearance, PairzeeTemplate.tide.appearance);
    expect(prefs.getString(PairzeeTemplate.preferenceKey), 'tide');
    expect(prefs.getString(PairzeeAppearance.preferenceKey), isNotNull);
    expect(find.text('Theme templates'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  test('missing or retired template ids fall back to Roseglass', () {
    expect(PairzeeTemplate.fromId(null), PairzeeTemplate.rose);
    expect(PairzeeTemplate.fromId('unrecognized'), PairzeeTemplate.rose);
    expect(PairzeeTemplate.fromId('dusk'), PairzeeTemplate.dusk);
  });
}
