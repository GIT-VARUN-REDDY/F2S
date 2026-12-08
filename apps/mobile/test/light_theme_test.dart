import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/calls/call_screen.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

void main() {
  test('light primary actions use the exact navigation gradient', () {
    const light = PairzeeColors.light;
    expect(light.brandGrad, light.activePillGrad);
    expect(light.onAccent, light.activePillInk);
    for (final end in light.brandGrad.colors) {
      final ratio = (end.computeLuminance() + 0.05) /
          (light.onAccent.computeLuminance() + 0.05);
      expect(ratio, greaterThan(4.5));
    }
    expect(PairzeeColors.dark.brandGrad.colors, [
      PairzeeColors.dark.tide,
      PairzeeColors.dark.cross,
      PairzeeColors.dark.ember,
    ]);
  });

  testWidgets('switching theme preserves the element hosting a live call',
      (tester) async {
    final mode = ValueNotifier(ThemeMode.light);
    addTearDown(mode.dispose);
    var ended = false;
    await tester.pumpWidget(ValueListenableBuilder<ThemeMode>(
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
    ));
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

    await tester.tap(find.byTooltip('End call'));
    expect(ended, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('light video call keeps controls readable over footage',
      (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var ended = false;
    await tester.pumpWidget(MaterialApp(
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
    ));
    expect(tester.widget<Text>(find.text('Nila')).style?.color,
        PairzeeColors.light.ink);
    expect(tester.widget<Text>(find.text('0:12')).style?.color,
        PairzeeColors.light.ink);
    await tester.tap(find.byTooltip('End call'));
    expect(ended, isTrue);
    expect(tester.takeException(), isNull);
  });
}
