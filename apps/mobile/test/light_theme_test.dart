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
