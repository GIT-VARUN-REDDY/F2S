import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/calls/screen_share_session.dart';

void main() {
  test('stopping or system revocation releases once and restores camera', () async {
    final sent = <String?>[], released = <String>[];
    final cancelIds = <String>[];
    late String id;
    final session = ScreenShareSession<String>(
      capture: (value) async {
        id = value;
        return 'screen';
      },
      cancelCapture: (value) async => cancelIds.add(value),
      send: (value) async => sent.add(value),
      release: (value) async => released.add(value),
      changed: (_) {},
      failed: () => fail('unexpected capture error'),
    );
    await session.begin();
    expect(session.isSharing, isTrue);
    await session.platformEnded('different-call');
    expect(session.isSharing, isTrue);
    await Future.wait([session.platformEnded(id), session.end()]);
    expect(sent, ['screen', null]);
    expect(released, ['screen']);
    expect(cancelIds, [id]);
    expect(session.phase, ScreenSharePhase.idle);
  });

  test('hangup cancels pending consent and never attaches a late track', () async {
    final ready = Completer<String>();
    final sent = <String?>[], released = <String>[];
    final cancelled = <String>[];
    final session = ScreenShareSession<String>(
      capture: (_) => ready.future,
      cancelCapture: (id) async => cancelled.add(id),
      send: (value) async => sent.add(value),
      release: (value) async => released.add(value),
      changed: (_) {},
      failed: () => fail('closed call should not toast'),
    );
    final starting = session.begin();
    final stopping = session.close();
    expect(cancelled, hasLength(1));
    ready.complete('late');
    await Future.wait([starting, stopping]);
    expect(sent, isEmpty);
    expect(released, ['late']);
  });

  test('stopping while replacing releases immediately and waits to restore', () async {
    final replaced = Completer<void>();
    final replacing = Completer<void>();
    final sent = <String?>[], released = <String>[];
    final session = ScreenShareSession<String>(
      capture: (_) async => 'screen',
      cancelCapture: (_) async {},
      send: (value) async {
        sent.add(value);
        if (value != null) {
          replacing.complete();
          await replaced.future;
        }
      },
      release: (value) async => released.add(value),
      changed: (_) {},
      failed: () => fail('unexpected capture error'),
    );
    final starting = session.begin();
    await replacing.future;
    final stopping = session.end();
    expect(released, ['screen']);
    expect(sent, ['screen']);
    replaced.complete();
    await Future.wait([starting, stopping]);
    expect(sent, ['screen', null]);
  });

  test('denied consent leaves the original sender untouched', () async {
    final errors = Completer<void>();
    final sent = <String?>[];
    final session = ScreenShareSession<String>(
      capture: (_) async => throw StateError('permission denied'),
      cancelCapture: (_) async {},
      send: (value) async => sent.add(value),
      release: (_) async {},
      changed: (_) {},
      failed: errors.complete,
    );
    await session.begin();
    await errors.future;
    expect(sent, isEmpty);
    expect(session.phase, ScreenSharePhase.idle);
  });
}
