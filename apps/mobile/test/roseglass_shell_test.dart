import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final paired in [true, false]) {
    testWidgets('header-free shell and unified settings, paired = $paired', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 690);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({
        'pairzee.discover_tutorial.a': true,
      });
      final state = AppState()
        ..booted = true
        ..user = UserMe.fromJson({
          'id': 'a',
          'name': 'Ari',
          'email': 'a@example.test',
          'onboarded': true,
          if (paired) 'pairId': 'room',
        });
      if (paired) {
        state.pair = PairDto.fromJson({
          'id': 'room',
          'partner': {'id': 'b', 'name': 'Nila'},
        }, 'a');
      }
      state.setTab(1);

      Future<void> step() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump();
      }

      await tester.pumpWidget(
        PairzeeApp(appState: state, checkForUpdates: false),
      );
      await step();
      final shell = tester.widget<Scaffold>(find.byType(Scaffold).first);
      expect(shell.bottomNavigationBar, isNotNull);
      expect(find.byKey(const ValueKey('bottom-nav-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('bottom-nav-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('bottom-nav-2')), findsOneWidget);
      expect(shell.appBar, isNull);
      expect(find.byKey(const ValueKey('shell-top-header')), findsNothing);

      // All navigation is accessible via the bottom tabs; the bell is Home-only.
      await tester.tap(find.byKey(const ValueKey('bottom-nav-0')));
      await step();
      expect(state.activeTab, paired ? 1 : 0);
      expect(find.byKey(const ValueKey('home-floating-notifications')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('bottom-nav-2')));
      await step();
      expect(state.activeTab, 2);
      expect(find.text('Edit profile'), findsOneWidget);
      expect(find.text('APPEARANCE'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-floating-notifications')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('settings-edit-profile')));
      await step();
      expect(find.text('First name'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await step();
      expect(state.activeTab, 2);
      expect(find.byKey(const ValueKey('settings')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await step();
      expect(state.activeTab, paired ? 1 : 0);

      await tester.tap(find.byKey(const ValueKey('bottom-nav-2')));
      await step();
      expect(state.activeTab, 2);
      await tester.tap(find.byKey(const ValueKey('bottom-nav-0')));
      await step();
      expect(state.activeTab, paired ? 1 : 0);
      await tester.tap(find.byKey(const ValueKey('bottom-nav-1')));
      await step();
      expect(state.activeTab, 1);
      if (paired) expect(state.pairHangoutOpen, isTrue);
      await tester.tap(find.byKey(const ValueKey('bottom-nav-0')));
      await step();
      if (paired) expect(state.pairHangoutOpen, isFalse);
      expect(tester.takeException(), isNull);
      await step();
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    });
  }
}
