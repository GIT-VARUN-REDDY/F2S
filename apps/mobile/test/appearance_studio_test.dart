import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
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
    final fontFile = Platform.environment['PAIRZEE_THEME_FONT'];
    if (fontFile != null && fontFile.isNotEmpty) {
      await tester.runAsync(() async {
        final bytes = await File(fontFile).readAsBytes();
        final data = bytes.buffer.asByteData(bytes.offsetInBytes, bytes.lengthInBytes);
        Future<ByteData> font() async => data;
        await (FontLoader('Roboto')..addFont(font())).load();
        await (FontLoader('Ahem')..addFont(font())).load();
        final material = File('${File(fontFile).parent.path}/MaterialIcons-Regular.otf');
        if (await material.exists()) {
          await (FontLoader('MaterialIcons')
            ..addFont(material.readAsBytes().then(ByteData.sublistView))).load();
        }
      });
    }
    await tester.binding.setSurfaceSize(const Size(390, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({
      PairzeeAppearance.preferenceKey: const PairzeeAppearance(
        light: AppearancePalette(background: Color(0xff123456)),
      ).encode(),
    });
    final state = AppState()
      ..user = UserMe.fromJson({'id': 'fixture', 'name': 'Ari', 'onboarded': true});
    const captureKey = ValueKey('template-capture');
    await tester.pumpWidget(RepaintBoundary(key: captureKey, child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildPairzeeTheme(Brightness.light),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: Scaffold(body: ProfileScreen(appState: state)),
    )));
    expect(find.byKey(const ValueKey('settings')), findsOneWidget);
    expect(find.text('Customize appearance'), findsNothing);
    expect(find.text('Customize PairSpace pills'), findsNothing);
    final entry = find.text('All themes');
    await tester.scrollUntilVisible(entry, 240,
        scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(tester.element(entry), alignment: .35);
    await tester.pump();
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
    // The preview controls can be evicted from the lazy ListView when a
    // template row is scrolled into view. Scroll back before finding them.
    final dark = find.text('Dark preview');
    await tester.scrollUntilVisible(dark, -170, scrollable: find.byType(Scrollable));
    await tester.pumpAndSettle();
    await _capture(tester, captureKey, 'pairzee-templates-light');
    await tester.tap(dark);
    await tester.pumpAndSettle();
    await _capture(tester, captureKey, 'pairzee-templates-dark');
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
    expect(find.text('All themes'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  test('missing or retired template ids fall back to Roseglass', () {
    expect(PairzeeTemplate.fromId(null), PairzeeTemplate.rose);
    expect(PairzeeTemplate.fromId('unrecognized'), PairzeeTemplate.rose);
    expect(PairzeeTemplate.fromId('dusk'), PairzeeTemplate.dusk);
  });
}

Future<void> _capture(WidgetTester tester, Key key, String name) async {
  final target = Platform.environment['PAIRZEE_THEME_SCREENSHOTS'];
  if (target == null || target.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.5);
    try {
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      final dir = await Directory(target).create(recursive: true);
      await File('${dir.path}/$name.png').writeAsBytes(bytes.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}
