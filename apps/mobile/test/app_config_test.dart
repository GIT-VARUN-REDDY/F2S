import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/config.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const key = 'pairzee.api_url';
  const retired = 'https://f2s-3xfa.onrender.com';
  const custom = 'https://pair.example.org/partner';

  test('a fresh install uses the build-time Pairzee server', () async {
    SharedPreferences.setMockInitialValues({});
    await AppConfig.load();
    expect(AppConfig.apiUrl, AppConfig.defaultApiUrl);
  });

  test('a saved retired address is cleared on upgrade', () async {
    SharedPreferences.setMockInitialValues({key: ' $retired/api/// '});
    await AppConfig.load();
    expect(AppConfig.apiUrl, AppConfig.defaultApiUrl);
    expect((await SharedPreferences.getInstance()).containsKey(key), isFalse);
  });

  test('a deliberate custom server is preserved across startup', () async {
    SharedPreferences.setMockInitialValues({key: custom});
    await AppConfig.load();
    expect(AppConfig.apiUrl, custom);
    expect((await SharedPreferences.getInstance()).getString(key), custom);
  });
}
