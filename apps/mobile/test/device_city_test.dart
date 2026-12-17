import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/device_city.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('app.pairzee/city');

  test('preserves a single place name, not a street or coordinate', () {
    expect(DeviceCity.cityLabel('  New   Delhi  '), 'New Delhi');
    expect(DeviceCity.cityLabel('ಬೆಂಗಳೂರು'), 'ಬೆಂಗಳೂರು');
    expect(DeviceCity.cityLabel('Bengaluru, Karnataka'), isNull);
    expect(DeviceCity.cityLabel('12.968'), isNull);
    expect(DeviceCity.cityLabel(null), isNull);
  });

  test('only uses valid coordinates and retains a safe unavailable fallback', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls++;
      expect(call.method, 'lookup');
      expect(call.arguments, {'lat': 12.0, 'lng': 77.0});
      if (calls == 1) return 'Bengaluru';
      throw PlatformException(code: 'OFFLINE');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    expect(await DeviceCity.lookup(200, 77), isNull);
    expect(calls, 0);
    expect(await DeviceCity.lookup(12, 77), 'Bengaluru');
    expect(await DeviceCity.lookup(12, 77), isNull);
  });
}
