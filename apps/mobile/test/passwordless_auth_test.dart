import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/api_client.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/auth/auth_screens.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

class _AuthApp extends AppState {
  int opens = 0;
  bool shouldOpen = true;
  @override
  Future<void> refreshSession() async {
    opens++;
    if (shouldOpen) user = UserMe.fromJson({'id': 'existing-user'});
  }
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
        'email sign-in uses a code and never a password (${brightness.name})',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final app = _AuthApp();
      addTearDown(app.dispose);
      final sends = <String>[];
      final proofs = <(String, String, String)>[];
      await tester.pumpWidget(MaterialApp(
        theme: buildPairzeeTheme(brightness),
        home: AuthScreen(
          appState: app,
          startEmail: (email) async {
            sends.add(email);
            return 60;
          },
          verifyEmail: (email, code, ref) async {
            proofs.add((email, code, ref));
            if (code == '999999') throw ApiError('Invalid code.');
          },
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.text('Continue with email'));
      await tester.pumpAndSettle();
      final email = find.byKey(const ValueKey('sign-in-email'));
      await tester.enterText(email, 'bad-email');
      await tester.tap(find.text('Send sign-in code'));
      await tester.pumpAndSettle();
      expect(sends, isEmpty);
      expect(find.text('Enter a valid email address.'), findsOneWidget);

      await tester.enterText(email, 'existing@example.test');
      await tester.tap(find.text('Send sign-in code'));
      await tester.pumpAndSettle();
      expect(sends, ['existing@example.test']);
      final code = find.byKey(const ValueKey('sign-in-code'));
      expect(code, findsOneWidget);
      expect(email, findsNothing);
      expect(find.text('Password'), findsNothing);
      final resend = tester.widget<TextButton>(
          find.ancestor(of: find.textContaining(RegExp(r'^Resend in \d+s$')), matching: find.byType(TextButton)));
      expect(resend.onPressed, isNull);

      await tester.enterText(code, '999999');
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(app.opens, 0);
      expect(find.text('Invalid code.'), findsOneWidget);

      await tester.enterText(code, '031274');
      app.shouldOpen = false;
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(proofs, [
        ('existing@example.test', '999999', ''),
        ('existing@example.test', '031274', '')
      ]);
      expect(app.opens, 1);
      expect(find.text('Opening Pairzee'), findsOneWidget);
      app.shouldOpen = true;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(app.user?.id, 'existing-user');
      expect(app.opens, 2);
      expect(proofs,
          hasLength(2)); // Session retry does not consume the code again.
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets(
      'Google opens directly, preserves an invite, and tolerates cancel',
      (tester) async {
    final app = _AuthApp();
    addTearDown(app.dispose);
    final refs = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: AuthScreen(
          appState: app,
          signInWithGoogle: (ref) async {
            refs.add(ref);
            return refs.length > 1;
          }),
    ));
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    expect(app.opens, 0);
    expect(find.text('Welcome to Pairzee'), findsOneWidget);
    await tester.tap(find.text('Have an invite code?'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'PAIRCODE');
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    expect(refs, ['', 'PAIRCODE']);
    expect(app.opens, 1);
    expect(app.user?.id, 'existing-user');
  });
}
