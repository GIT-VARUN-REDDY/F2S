import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/features/auth/auth_screens.dart';
import 'package:pairzee/features/shell/pairzee_heart_mark.dart';
import 'package:pairzee/features/shell/pairzee_opening_screen.dart';
import 'package:pairzee/main.dart';

class _BootState extends AppState {
  void finishBoot() {
    booted = true;
    notifyListeners();
  }
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('captures the logo-only opening motion in ${brightness.name}', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final boundary = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: boundary,
        child: const MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PairzeeOpeningScreen(),
        ),
      ));
      final target = Platform.environment['PAIRZEE_OUR_WORLD_SHOTS'];
      for (final (label, elapsed) in [
        ('start', 0), ('pop', 180), ('settle', 340),
      ]) {
        if (elapsed > 0) await tester.pump(Duration(milliseconds: elapsed));
        expect(find.byType(PairzeeHeartMark), findsOneWidget);
        expect(find.text('Pairzee'), findsNothing);
        if (target != null) {
          await tester.runAsync(() async {
            final render = boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
            final frame = await render.toImage(pixelRatio: 2);
            try {
              final png = await frame.toByteData(format: ui.ImageByteFormat.png);
              await Directory(target).create(recursive: true);
              await File('$target/${brightness.name}-two-worlds-$label.png')
                  .writeAsBytes(png!.buffer.asUint8List());
            } finally { frame.dispose(); }
          });
        }
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('matches the Android launch color in ${brightness.name}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final state = _BootState()
        ..themeMode =
            brightness == Brightness.light ? ThemeMode.dark : ThemeMode.light;
      addTearDown(state.dispose);

      await tester
          .pumpWidget(PairzeeApp(appState: state, checkForUpdates: false));
      final splash = find.byType(PairzeeOpeningScreen);
      final mark = find.descendant(
        of: splash,
        matching: find.byType(PairzeeHeartMark),
      );
      expect(tester.getCenter(mark), const Offset(195, 422));
      expect(tester.getSize(mark), const Size.square(80));
      expect(
        tester
            .widget<Scaffold>(find.descendant(
              of: splash,
              matching: find.byType(Scaffold),
            ))
            .backgroundColor,
        brightness == Brightness.dark
            ? const Color(0xFF101015)
            : const Color(0xFFF6F7FC),
      );

      expect(find.text('Pairzee'), findsNothing);
      expect(find.text('One real person. One real connection.'), findsNothing);
      final tween = find.byKey(const ValueKey('opening-logo-pop'));
      final transform = find.descendant(of: tween, matching: find.byType(Transform));
      final initial = tester.widget<Transform>(transform).transform.entry(0, 0);
      state.finishBoot();
      await tester.pump(const Duration(milliseconds: 180));
      expect(splash, findsOneWidget);
      expect(tester.widget<Transform>(transform).transform.entry(0, 0),
          greaterThan(initial));
      await tester.pump(const Duration(milliseconds: 350));
      expect(splash, findsNothing);
      expect(find.byType(AuthScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('centered logo fits a short viewport with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 220);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(2)),
        child: child!,
      ),
      home: const PairzeeOpeningScreen(),
    ));
    expect(tester.getCenter(find.byType(PairzeeHeartMark)),
        const Offset(160, 110));
    expect(find.text('Pairzee'), findsNothing);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion keeps the logo static and does not delay boot', (tester) async {
    final state = _BootState();
    addTearDown(state.dispose);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(PairzeeApp(appState: state, checkForUpdates: false));
    final tween = find.byKey(const ValueKey('opening-logo-pop'));
    final transform = find.descendant(of: tween, matching: find.byType(Transform));
    expect(tester.widget<Transform>(transform).transform.entry(0, 0), 1);
    state.finishBoot();
    await tester.pump();
    expect(find.byType(AuthScreen), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 520));
  });
}
