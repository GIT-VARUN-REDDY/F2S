import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final reduce in [false, true]) {
    testWidgets('one destination indicator moves; reduced motion = $reduce', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 690);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: reduce);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      SharedPreferences.setMockInitialValues({});
      final state = AppState()
        ..booted = true
        ..user = UserMe.fromJson({
          'id': 'a',
          'name': 'Ari',
          'email': 'a@example.test',
          'onboarded': true,
        });
      state.setTab(1);
      final semantics = tester.ensureSemantics();

      await tester
          .pumpWidget(PairzeeApp(appState: state, checkForUpdates: false));
      await tester.pump(const Duration(milliseconds: 350));
      final indicator = find.byKey(const ValueKey('roseglass-nav-indicator'));
      expect(indicator, findsOneWidget);
      expect(find.bySemanticsLabel('Discover'), findsOneWidget);
      expect(find.bySemanticsLabel('Find Pair'), findsNothing);
      final start = tester.getCenter(indicator).dx;
      expect(start, closeTo(160, 1));

      await tester.tap(find.bySemanticsLabel('Settings'));
      await tester.pump();
      expect(state.activeTab, 2);
      final target = tester.getCenter(find.bySemanticsLabel('Settings')).dx;
      if (reduce) {
        expect(tester.getCenter(indicator).dx, closeTo(target, 1));
      } else {
        await tester.pump(const Duration(milliseconds: 64));
        final moving = tester.getCenter(indicator).dx;
        expect(moving, greaterThan(start));
        expect(moving, lessThan(target));
        await tester.pump(const Duration(milliseconds: 275));
        expect(tester.getCenter(indicator).dx, closeTo(target, 1));
      }
      expect(indicator, findsOneWidget);
      expect(find.text('Profile settings'), findsOneWidget);
      expect(find.text('Appearance'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Pair Space'));
      await tester.pump();
      expect(state.activeTab, 1);
      if (!reduce) {
        await tester.pump(const Duration(milliseconds: 80));
        final reverse = tester.getCenter(indicator).dx;
        expect(reverse, greaterThan(start));
        expect(reverse, lessThan(target));
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(tester.getCenter(indicator).dx, closeTo(start, 1));
      // Allow the existing fire-and-forget activity event to finish in FakeAsync.
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump();
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    });
  }
}
