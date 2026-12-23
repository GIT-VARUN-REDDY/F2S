import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/profile/profile_screen.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('Settings detail opens immediately in ${brightness.name}',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 780));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final state = AppState()
        ..user = UserMe.fromJson({
          'id': 'settings-switch-fixture',
          'name': 'Ari',
          'onboarded': true,
        });

      await tester.pumpWidget(MaterialApp(
        theme: buildPairzeeTheme(brightness),
        home: Scaffold(body: ProfileScreen(appState: state)),
      ));
      final general = find.byTooltip('Back to Settings');
      final profile = find.byKey(const ValueKey('settings-edit-profile'));
      final generalSection = find.byKey(const ValueKey('settings'));
      final profileSection = find.byKey(const ValueKey('edit'));
      final name = find.widgetWithText(TextField, 'First name');

      expect(generalSection, findsOneWidget);
      expect(profileSection, findsNothing);
      await tester.tap(profile);
      // Do not settle: the detail opens immediately.
      await tester.pump();
      expect(profileSection, findsOneWidget);
      expect(generalSection, findsNothing);
      expect(name, findsOneWidget);

      await tester.ensureVisible(name);
      await tester.enterText(name, 'Ari draft');
      await tester.pump();
      await tester.drag(find.byType(ListView).first, const Offset(0, 700));
      await tester.pumpAndSettle();
      await tester.ensureVisible(general);
      await tester.tap(general);
      await tester.pump();
      expect(generalSection, findsOneWidget);
      expect(profileSection, findsNothing);

      // The draft persists across detail and overview.
      await tester.tap(profile);
      await tester.pump();
      expect(profileSection, findsOneWidget);
      expect(generalSection, findsNothing);
      expect(tester.widget<TextField>(name).controller!.text, 'Ari draft');
      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(state.user!.name, 'Ari');

      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    });
  }
}
