import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/temporary_media.dart';
import 'package:pairzee/features/pair/chat_voice_recorder.dart';
import 'package:record/record.dart';

class _Recorder implements AudioRecorder {
  bool allowed = true;
  bool invalidFile = false;
  Completer<void>? gate;
  File? path;
  int starts = 0;
  int cancels = 0;
  int permissions = 0;
  final disposed = Completer<void>();

  @override
  Future<bool> hasPermission({bool request = true}) async {
    permissions++;
    return allowed;
  }

  @override
  Future<void> start(RecordConfig config, {required String path}) async {
    expect(config.encoder, AudioEncoder.aacLc);
    starts++;
    this.path = File(path);
    await gate?.future;
    if (!invalidFile) await this.path!.writeAsBytes([0, 1, 2, 3]);
  }

  @override
  Future<String?> stop() async => path?.path;

  @override
  Future<void> cancel() async => cancels++;

  @override
  Future<void> dispose() async => disposed.complete();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory dir;
  late TemporaryMedia scratch;
  late _Recorder platform;
  late ChatVoiceRecorder recorder;
  late bool paired;
  late List<String> uploaded;
  late bool failUpload;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('voice-recorder-test-');
    scratch = TemporaryMedia(cacheDirectory: () async => dir);
    platform = _Recorder();
    paired = true;
    uploaded = [];
    failUpload = false;
    recorder = ChatVoiceRecorder(
      recorder: platform,
      scratch: scratch,
      canUse: () => paired,
      minDuration: Duration.zero,
      send: (file, seconds) async {
        expect(await file.length(), greaterThan(0));
        expect(seconds, inInclusiveRange(0.4, 299.0));
        uploaded.add(file.path);
        if (failUpload) throw StateError('No network');
      },
    );
  });

  tearDown(() async {
    if (!platform.disposed.isCompleted) recorder.dispose();
    await platform.disposed.future;
    await dir.delete(recursive: true);
  });

  test('denied permission is actionable and never starts the mic', () async {
    platform.allowed = false;
    await recorder.toggle();
    expect(recorder.phase, ChatVoicePhase.idle);
    expect(recorder.error, contains('Allow microphone access'));
    expect(platform.starts, 0);
  });

  test('tap to record, stop and send exactly one file', () async {
    await Future.wait([recorder.toggle(), recorder.toggle()]);
    expect(platform.permissions, 1);
    expect(platform.starts, 1);
    expect(recorder.phase, ChatVoicePhase.recording);
    await Future.wait([recorder.toggle(), recorder.toggle()]);
    expect(recorder.phase, ChatVoicePhase.idle);
    expect(uploaded, [platform.path!.path]);
    expect(await platform.path!.exists(), false);
  });

  test(
    'failed upload preserves recording for a retry without rerecording',
    () async {
      await recorder.toggle();
      failUpload = true;
      await recorder.toggle();
      expect(recorder.phase, ChatVoicePhase.ready);
      expect(recorder.error, contains('Retry'));
      expect(await platform.path!.exists(), true);
      failUpload = false;
      await recorder.toggle();
      expect(uploaded, [platform.path!.path, platform.path!.path]);
      expect(platform.starts, 1);
      expect(await platform.path!.exists(), false);
    },
  );

  test('discard while recording releases mic without uploading', () async {
    await recorder.toggle();
    await recorder.discard();
    expect(platform.cancels, 1);
    expect(recorder.phase, ChatVoicePhase.idle);
    expect(await platform.path!.exists(), false);
    expect(uploaded, isEmpty);
  });

  test('missing native output is actionable and never uploaded', () async {
    platform.invalidFile = true;
    await recorder.toggle();
    await recorder.toggle();
    expect(recorder.phase, ChatVoicePhase.idle);
    expect(recorder.error, contains('Couldn’t save'));
    expect(uploaded, isEmpty);
  });

  test('pair lost while native start is pending cancels capture', () async {
    platform.gate = Completer<void>();
    final start = recorder.toggle();
    while (platform.starts == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    paired = false;
    recorder.interrupt();
    platform.gate!.complete();
    await start;
    expect(platform.cancels, 1);
    expect(recorder.phase, ChatVoicePhase.idle);
    expect(await platform.path!.exists(), false);
    expect(uploaded, isEmpty);
  });

  test('closing the sheet releases mic and deletes unfinished audio', () async {
    await recorder.toggle();
    recorder.dispose();
    await platform.disposed.future;
    expect(platform.cancels, 1);
    expect(await platform.path!.exists(), false);
    expect(uploaded, isEmpty);
  });
}
