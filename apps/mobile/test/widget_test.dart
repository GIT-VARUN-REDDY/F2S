import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/config.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/core/update_service.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

void main() {
  test('UpdateService.isNewerVersion compares semantic versions accurately', () {
    expect(UpdateService.isNewerVersion('v1.0.1', '1.0.0'), isTrue);
    expect(UpdateService.isNewerVersion('v1.1.0', '1.0.9'), isTrue);
    expect(UpdateService.isNewerVersion('v1.0.0', '1.0.0'), isFalse);
    expect(UpdateService.isNewerVersion('1.0.0', '1.0.1'), isFalse);
  });

  test('AppConfig.normalizeBaseUrl strips trailing slashes and /api suffix', () {
    expect(AppConfig.normalizeBaseUrl('https://f2s-api.onrender.com/'), 'https://f2s-api.onrender.com');
    expect(AppConfig.normalizeBaseUrl('https://f2s-api.onrender.com/api/'), 'https://f2s-api.onrender.com');
    expect(AppConfig.normalizeBaseUrl('https://f2s-api.onrender.com/api'), 'https://f2s-api.onrender.com');
  });

  test('UserMe.fromJson parses full user payload safely', () {
    final me = UserMe.fromJson({
      'id': 'u1',
      'email': 'a@b.com',
      'name': 'Ari',
      'onboarded': true,
      'discoverable': true,
      'settings': {'dnd': true},
      'verification': {'status': 'verified'},
      'interests': ['gaming', 'music'],
      'location': {'lat': 17.38, 'lng': 78.48},
    });
    expect(me.id, 'u1');
    expect(me.name, 'Ari');
    expect(me.dnd, isTrue);
    expect(me.verificationStatus, 'verified');
    expect(me.interests, ['gaming', 'music']);
    expect(me.lat, closeTo(17.38, 0.001));
  });

  test('Android Pair Space reads the API partner photo, presence and stats', () {
    final pair = PairDto.fromJson({
      'id': 'pair',
      'partner': {
        'id': 'b', 'name': 'Nila', 'online': true,
        'photo': {'publicId': 'one', 'thumb': 'https://example.test/one'},
      },
      'stats': {
        'games': 5, 'myWins': 2, 'partnerWins': 3,
        'streak': {'holder': 'partner', 'count': 2},
      },
    }, 'a');
    expect(pair.partner.isOnline, isTrue);
    expect(pair.partner.photos.single.publicId, 'one');
    expect(pair.stats.myWins, 2);
    expect(pair.stats.partnerWins, 3);
    expect(pair.stats.streakHolder, 'b');
  });

  testWidgets('Pairzee themes and LiquidGlassCard render cleanly', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildPairzeeTheme(Brightness.light),
        darkTheme: buildPairzeeTheme(Brightness.dark),
        themeMode: ThemeMode.dark,
        home: const Scaffold(
          body: Center(
            child: LiquidGlassCard(
              child: Text('Pairzee'),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Pairzee'), findsOneWidget);
  });
}
