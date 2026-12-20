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

      state.finishBoot();
      await tester.pump();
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
    expect(tester.takeException(), isNull);
  });
}
