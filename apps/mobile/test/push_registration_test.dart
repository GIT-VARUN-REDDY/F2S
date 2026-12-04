import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/push_registration.dart';

void main() {
  test('signed-in cold start waits for Firebase, permission and token',
      () async {
    final permission = Completer<bool>();
    final registered = <String>[];
    var initCount = 0;
    final push = PushRegistration(
      initialize: () {
        initCount++;
        return permission.future;
      },
      hasSession: () => true,
      loadToken: () async => 'test-device',
      register: (token) async => registered.add(token),
    );
    final boot = push.ready();
    final first = push.sync();
    final second = push.sync();
    expect(second, same(first));
    expect(registered, isEmpty);
    permission.complete(true);
    expect(await boot, isTrue);
    await first;
    expect(initCount, 1);
    expect(registered, ['test-device']);
  });

  test('keeps test builds without Firebase functional', () async {
    final push = PushRegistration(
      initialize: () async => false,
      hasSession: () => true,
      loadToken: () async => fail('no Firebase configured'),
      register: (_) async => fail('must not register'),
    );
    await push.sync();
  });

  test('logout while permission is pending does not register to a new session',
      () async {
    final permission = Completer<bool>();
    var account = 'original';
    final push = PushRegistration(
      initialize: () => permission.future,
      hasSession: () => true,
      loadToken: () async => 'test-device',
      register: (_) async => fail('must not register to another account'),
    );
    final job = push.sync(stillCurrent: () => account == 'original');
    account = 'different';
    permission.complete(true);
    await job;
  });

  test('token refresh during getToken does not restore the older token',
      () async {
    final loaded = Completer<String>();
    final registered = <String>[];
    final push = PushRegistration(
      initialize: () async => true,
      hasSession: () => true,
      loadToken: () => loaded.future,
      register: (token) async => registered.add(token),
    );
    final first = push.sync();
    await Future<void>.delayed(Duration.zero);
    final refresh = push.refresh('new');
    loaded.complete('old');
    await Future.wait([first, refresh]);
    expect(registered, isNotEmpty);
    expect(registered.every((token) => token == 'new'), isTrue);
  });

  test('a failed registration can be retried', () async {
    var calls = 0;
    final push = PushRegistration(
      initialize: () async => true,
      hasSession: () => true,
      loadToken: () async => 'test-device',
      register: (_) async {
        if (++calls == 1) throw StateError('offline');
      },
    );
    await expectLater(push.sync(), throwsStateError);
    await push.sync();
    expect(calls, 2);
  });
  test('a temporary Firebase startup failure can recover on resume', () async {
    var readyCalls = 0;
    final tokens = <String>[];
    final push = PushRegistration(
      initialize: () async => ++readyCalls > 1,
      hasSession: () => true,
      loadToken: () async => 'device',
      register: (token) async => tokens.add(token),
    );
    await push.sync();
    expect(tokens, isEmpty);
    await push.sync();
    expect(tokens, ['device']);
  });

  test('new account registration is not swallowed by an old account flight',
      () async {
    final task = Completer<String>();
    var activeAccount = 'old';
    final registered = <String>[];
    final push = PushRegistration(
      initialize: () async => true,
      hasSession: () => true,
      loadToken: () => task.future,
      register: (_) async => registered.add(activeAccount),
    );
    final old = push.sync(scope: 'old', stillCurrent: () => activeAccount == 'old');
    await Future<void>.delayed(Duration.zero);
    activeAccount = 'new';
    final next = push.sync(scope: 'new', stillCurrent: () => activeAccount == 'new');
    task.complete('device');
    await Future.wait([old, next]);
    expect(registered, ['new']);
  });
}
