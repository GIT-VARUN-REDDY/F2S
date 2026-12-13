import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/api_client.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/profile/profile_photo_gate.dart';
import 'package:pairzee/main.dart';

UserMe account({bool requiredPhoto = true}) => UserMe.fromJson({
      'id': 'account',
      'onboarded': true,
      'pairId': 'pair',
      'profilePhotoRequired': requiredPhoto,
    });

class _App extends AppState {
  _App() {
    user = account();
    booted = true;
  }

  @override
  void setUser(UserMe next) {
    user = next;
    notifyListeners();
  }

  @override
  Future<void> refreshSession() async {}
}

void main() {
  testWidgets('existing unapproved account sees a repair gate, not Find Pair',
      (tester) async {
    final app = _App();
    await tester.pumpWidget(PairzeeApp(appState: app, checkForUpdates: false));
    expect(find.text('Show your real face'), findsOneWidget);
    expect(find.text('Find your pair'), findsNothing);
    expect(find.text('Sign out'), findsOneWidget);
    expect(find.text('Delete account'), findsOneWidget);
    expect(app.user?.pairId, 'pair');
  });

  testWidgets('no-face response holds the gate and a valid retry unlocks',
      (tester) async {
    final app = _App();
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
        home: ProfilePhotoGate(
      appState: app,
      pickPhoto: (_) async => 'test-placeholder',
      checkPhoto: (_) async {
        if (++calls == 1) {
          throw ApiError('We found more than one face. Choose a photo with only you in it.', code: 'PROFILE_PHOTO_NO_CLEAR_FACE');
        }
        return account(requiredPhoto: false);
      },
    )));
    final pick = find.text('Choose a photo');
    await tester.ensureVisible(pick);
    await tester.tap(pick);
    await tester.pumpAndSettle();
    expect(find.textContaining('more than one face.'), findsOneWidget);
    expect(app.user?.profilePhotoRequired, isTrue);
    await tester.ensureVisible(pick);
    await tester.tap(pick);
    await tester.pumpAndSettle();
    expect(app.user?.profilePhotoRequired, isFalse);
    expect(app.user?.pairId, 'pair');
  });
}
