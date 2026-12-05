import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/media_decode.dart';
import 'package:pairzee/core/temporary_media.dart';

void main() {
  late Directory cache;
  late TemporaryMedia media;
  late DateTime now;

  setUp(() async {
    cache = await Directory.systemTemp.createTemp('pairzee-media-test-');
    now = DateTime.now();
    media = TemporaryMedia(cacheDirectory: () async => cache, now: () => now);
  });

  tearDown(() => cache.delete(recursive: true));

  test('keeps recent shares and removes stale generated files only', () async {
    final own = await media.create(TemporaryMediaKind.drawing);
    await own.writeAsBytes(List<int>.filled(256, 10));
    final unowned = await File(
      '${cache.path}/my-photo.png',
    ).writeAsString('keep');
    final besideOwned = await File(
      '${own.parent.path}/keep.txt',
    ).writeAsString('keep');
    final voice = await media.create(TemporaryMediaKind.voice);
    await voice.writeAsString('voice');
    final recent = await media.create(TemporaryMediaKind.drawing);
    await recent.writeAsString('new');
    await own.setLastModified(now.subtract(const Duration(days: 2)));

    final next = await media.create(TemporaryMediaKind.drawing);
    expect(next.path, isNot(recent.path));
    expect(await own.exists(), false);
    expect(await recent.exists(), true);
    expect(await unowned.readAsString(), 'keep');
    expect(await besideOwned.readAsString(), 'keep');
    expect(await voice.readAsString(), 'voice');
  });

  test(
    'caps old exports without deleting files in the share handoff grace period',
    () async {
      final exports = <File>[];
      for (var i = 0; i < 14; i++) {
        final file = await media.create(TemporaryMediaKind.drawing);
        await file.writeAsString('drawing');
        await file.setLastModified(now.subtract(Duration(seconds: 14 - i)));
        exports.add(file);
      }
      expect(await exports.first.exists(), true);
      now = now.add(TemporaryMedia.handoffGrace + const Duration(seconds: 1));
      await media.create(TemporaryMediaKind.drawing);
      final survivorCount = (await Future.wait(
        exports.map((file) => file.exists()),
      ))
          .where((exists) => exists)
          .length;
      expect(survivorCount, TemporaryMedia.maxRetainedPerKind - 1);
      expect(await exports.last.exists(), true);
    },
  );

  test(
    'uploaded voice cleanup cannot delete picker paths or symlinks',
    () async {
      final recording = await media.create(TemporaryMediaKind.voice);
      await recording.writeAsString('uploaded clip');
      final photo = await File(
        '${cache.path}/photo.jpg',
      ).writeAsString('source');
      await media.discard(photo, TemporaryMediaKind.voice);
      await media.discard(recording, TemporaryMediaKind.drawing);
      expect(await photo.exists(), true);
      expect(await recording.exists(), true);
      final alias = Link('${recording.parent.path}/untouched-link');
      await alias.create(photo.path);
      await media.discard(recording, TemporaryMediaKind.voice);
      expect(await recording.exists(), false);
      expect(await alias.exists(), true);
      expect(await photo.readAsString(), 'source');
    },
  );

  testWidgets(
    'decode width follows density, buckets nearby values, and has a cap',
    (tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(devicePixelRatio: 3),
          child: Builder(
            builder: (ctx) {
              context = ctx;
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(mediaDecodeWidth(context, 44 * 1.25), 192);
      expect(mediaDecodeWidth(context, 45 * 1.25), 192);
      expect(mediaDecodeWidth(context, 210), 640);
      expect(mediaDecodeWidth(context, 1000), 1024);
    },
  );
  test('a 1600 by 1200 chat photo decodes to 640 by 480 at 3x', () async {
    final recording = ui.PictureRecorder();
    final canvas = Canvas(recording);
    canvas.drawColor(const Color(0xffeaaaca), BlendMode.src);
    final picture = recording.endRecording();
    final fixture = await picture.toImage(1600, 1200);
    try {
      final data = (await fixture.toByteData(format: ui.ImageByteFormat.png))!;
      final png =
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      final original = await ui.instantiateImageCodec(png);
      final resized = await ui.instantiateImageCodec(png, targetWidth: 640);
      final full = (await original.getNextFrame()).image;
      final bounded = (await resized.getNextFrame()).image;
      try {
        expect((full.width, full.height), (1600, 1200));
        expect((bounded.width, bounded.height), (640, 480));
        expect(full.width * full.height * 4, 7680000);
        expect(bounded.width * bounded.height * 4, 1228800);
      } finally {
        full.dispose();
        bounded.dispose();
        original.dispose();
        resized.dispose();
      }
    } finally {
      fixture.dispose();
      picture.dispose();
    }
  });
}
