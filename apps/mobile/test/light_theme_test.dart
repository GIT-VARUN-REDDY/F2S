import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/calls/call_screen.dart';
import 'package:pairzee/theme/pairzee_theme.dart';
import 'package:pairzee/theme/pairzee_templates.dart';

void main() {
  test('cool actions and lavender navigation remain distinct and readable', () {
    const light = PairzeeColors.light;
    expect(light.brandGrad, isNot(light.activePillGrad));
    expect(light.onAccent, light.activePillInk);
    for (final end in light.brandGrad.colors) {
      expect(end.b, greaterThan(end.r));
      final ratio = (end.computeLuminance() + 0.05) /
          (light.onAccent.computeLuminance() + 0.05);
      expect(ratio, greaterThan(4.5));
    }
    const dark = PairzeeColors.dark;
    for (final color in dark.brandGrad.colors) {
      expect(color.b, greaterThan(color.r));
      final ratio = (color.computeLuminance() + 0.05) /
          (dark.onAccent.computeLuminance() + 0.05);
      expect(ratio, greaterThan(4.5));
    }
  });

  test('the former warm template preference keeps its slot as Blue Hour', () {
    final template = PairzeeTemplate.fromId('sunset');
    expect(template, PairzeeTemplate.blueHour);
    for (final accent in [template.appearance.light.accent!,
      template.appearance.dark.accent!]) {
      expect(accent.b, greaterThan(accent.r));
    }
  });

  testWidgets('switching theme preserves the element hosting a live call', (
    tester,
  ) async {
    final mode = ValueNotifier(ThemeMode.light);
    addTearDown(mode.dispose);
    var ended = false;
    await tester.pumpWidget(
      ValueListenableBuilder<ThemeMode>(
        valueListenable: mode,
        builder: (_, current, __) => MaterialApp(
          theme: buildPairzeeTheme(Brightness.light),
          darkTheme: buildPairzeeTheme(Brightness.dark),
          themeMode: current,
          home: LiquidBackdrop(
            child: PairzeeCallScreen(
              phase: PairzeeCallPhase.active,
              partnerName: 'Nila',
              video: false,
              elapsed: '0:12',
              onEnd: () => ended = true,
            ),
          ),
        ),
      ),
    );
    final original = tester.element(find.byType(PairzeeCallScreen));
    expect(original, isNotNull);

    for (final next in [ThemeMode.dark, ThemeMode.light, ThemeMode.dark]) {
      mode.value = next;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.element(find.byType(PairzeeCallScreen)), same(original));
      expect(find.text('Nila'), findsOneWidget);
      expect(ended, isFalse);
    }

    final mute = find.byKey(const ValueKey('call-option-Mute'));
    expect(tester.getSize(mute).shortestSide, greaterThanOrEqualTo(48));
    expect(find.byKey(const ValueKey('call-action-fill-Mute')), findsOneWidget);
    expect(find.byKey(const ValueKey('video-call-header-timer')), findsNothing);
    expect(find.byKey(const ValueKey('call-action-fill-End call')),
        findsOneWidget);
    await tester.tap(find.byTooltip('End call'));
    expect(ended, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('light video call keeps controls readable over footage', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var ended = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildPairzeeTheme(Brightness.light),
        home: PairzeeCallScreen(
          phase: PairzeeCallPhase.active,
          partnerName: 'Nila',
          elapsed: '0:12',
          video: true,
          remoteVideo: const ColoredBox(color: Colors.white),
          onEnd: () => ended = true,
          onMute: () {},
        ),
      ),
    );
    expect(tester.widget<Text>(find.text('Nila')).style?.color, Colors.white);
    expect(tester.widget<Text>(find.text('0:12')).style?.color, Colors.white);
    final glass = tester
        .widgetList<DecoratedBox>(
          find.byWidgetPredicate(
            (widget) =>
                widget is DecoratedBox &&
                widget.key is ValueKey<String> &&
                (widget.key! as ValueKey<String>).value.startsWith(
                      'light-call-video-glass-',
                    ),
          ),
        )
        .map((layer) => (layer.decoration as BoxDecoration).color!)
        .toList();
    expect(glass, hasLength(1));
    for (final tint in glass) {
      expect(tint.a, greaterThan(0));
      expect(tint.a, lessThan(.75));
      final worstCase = Color.alphaBlend(tint, Colors.white);
      expect(1.05 / (worstCase.computeLuminance() + .05), greaterThan(4.5));
    }
    final mute = find.byKey(const ValueKey('call-option-Mute'));
    expect(tester.getSize(mute).shortestSide, greaterThanOrEqualTo(48));
    final mutePill = tester.widget<Ink>(
      find.byKey(const ValueKey('call-action-fill-Mute')),
    );
    final muteTint = (mutePill.decoration! as BoxDecoration).color!;
    final muteOverWhite = Color.alphaBlend(muteTint, Colors.white);
    expect(1.05 / (muteOverWhite.computeLuminance() + .05), greaterThan(4.5));
    expect(find.byKey(const ValueKey('video-call-header-timer')), findsOneWidget);
    expect(find.byKey(const ValueKey('call-action-fill-End call')),
        findsOneWidget);
    await tester.tap(find.byTooltip('End call'));
    expect(ended, isTrue);
    expect(tester.takeException(), isNull);
  });
}
