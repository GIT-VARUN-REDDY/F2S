import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/api_client.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final example = UserMe.fromJson({'id': 'example', 'name': 'Ari'});

  test('a service outage preserves the existing session and offers a retry',
      () async {
    final state = AppState(
      loadCurrentUser: () async =>
          throw ApiError('Unavailable', statusCode: 503),
    )..user = example;

    await state.refreshSession();

    expect(state.user, same(example));
    expect(state.sessionError, isNotNull);
    expect(state.recoveringSession, isFalse);
  });

  test('an expired session clears account-specific UI state', () async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(
      loadCurrentUser: () async => throw ApiError('Ended', statusCode: 401),
    )..user = example;
    state.unreadChat = 5;
    state.chatSheetOpen = true;
    state.activeTab = 1;

    await state.refreshSession();

    expect(state.user, isNull);
    expect(state.sessionError, isNull);
    expect(state.unreadChat, 0);
    expect(state.chatSheetOpen, isFalse);
    expect(state.activeTab, 0);
  });

  test('concurrent refreshes share one request', () async {
    var calls = 0;
    final blocker = Completer<UserMe?>();
    final state = AppState(loadCurrentUser: () {
      calls++;
      return blocker.future;
    });
    final first = state.refreshSession();
    final second = state.refreshSession();
    blocker.completeError(ApiError('Unavailable', statusCode: 503));

    await Future.wait([first, second]);

    expect(calls, 1);
    expect(state.recoveringSession, isFalse);
  });
}
