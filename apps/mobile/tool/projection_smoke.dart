import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

const control = MethodChannel('app.pairzee/screen_capture_control');
const events = EventChannel('app.pairzee/screen_capture');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  var started = false;
  Future<void> exercise() async {
    final stopped = <String, Completer<String>>{};
    final listener = events.receiveBroadcastStream().listen((data) {
      if (data is Map && data['captureId'] is String && data['trackId'] is String) {
        final expected = stopped[data['captureId']];
        if (expected != null && !expected.isCompleted) expected.complete(data['trackId'] as String);
      }
    });
    Future<MediaStream> request(String id) => navigator.mediaDevices.getDisplayMedia({
      'audio': false, 'video': true, 'pairzeeCaptureId': id,
    }).timeout(const Duration(seconds: 60));
    Future<void> rejected(String id, {bool cancel = false}) async {
      print('PZ_SMOKE_PROMPT_$id');
      final future = request(id);
      // Simulate an ended call while the system consent dialog is still present.
      final timer = cancel ? Timer(const Duration(seconds: 6), () => control.invokeMethod<void>('cancel', id)) : null;
      try {
        final stream = await future;
        for (final track in stream.getTracks()) { await track.stop(); }
        await stream.dispose();
      } on TimeoutException { rethrow; }
      catch (_) { print('PZ_SMOKE_REJECTED_$id'); return; }
      finally { timer?.cancel(); }
      throw StateError('Projection was unexpectedly accepted: $id');
    }
    Future<void> approved(String id, {required bool lock}) async {
      final end = stopped[id] = Completer<String>();
      print('PZ_SMOKE_PROMPT_$id');
      final stream = await request(id);
      try {
        if (stream.getVideoTracks().length != 1 || stream.getAudioTracks().isNotEmpty) {
          throw StateError('Expected exactly one video track and no audio');
        }
        print('PZ_SMOKE_CAPTURE_$id');
        if (!lock) {
          await Future<void>.delayed(const Duration(seconds: 3));
          await control.invokeMethod<void>('cancel', id);
        }
        final trackId = await end.future.timeout(const Duration(seconds: 25));
        if (trackId != stream.getVideoTracks().single.id) throw StateError('Wrong terminated track');
        print('PZ_SMOKE_STOPPED_$id');
      } finally {
        for (final track in stream.getTracks()) { await track.stop(); }
        await stream.dispose();
      }
    }
    try {
      // ADB dismisses denial and the stale dialog after native cancel.
      await rejected('DENY');
      await Future<void>.delayed(const Duration(seconds: 2));
      await rejected('LATE', cancel: true);
      await Future<void>.delayed(const Duration(seconds: 14));
      await approved('HANGUP', lock: false);
      await Future<void>.delayed(const Duration(seconds: 3));
      await approved('LOCK', lock: true);
      print('PZ_SMOKE_PASS');
    } catch (e) { print('PZ_SMOKE_FAIL $e'); }
    finally { await listener.cancel(); }
  }
  runApp(MaterialApp(home: Scaffold(body: Center(child: FilledButton(
    onPressed: () { if (!started) { started = true; unawaited(exercise()); } },
    child: const Text('Start synthetic projection test'),
  )))));
}
