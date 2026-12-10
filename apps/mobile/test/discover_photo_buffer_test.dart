import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/discover/discover_photo_buffer.dart';

class _ControlledPhoto extends ImageProvider<_ControlledPhoto> {
  _ControlledPhoto(this.id, this.started);
  final int id;
  final List<int> started;
  final _frame = Completer<ImageInfo>();

  void finish(ui.Image frame) =>
      _frame.complete(ImageInfo(image: frame.clone()));

  @override
  Future<_ControlledPhoto> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
      _ControlledPhoto key, ImageDecoderCallback decode) {
    started.add(id);
    return OneFrameImageStreamCompleter(_frame.future);
  }
}

void main() {
  testWidgets(
      'warm five upcoming cards, cap decode concurrency, and release old keys',
      (tester) async {
    final frame = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder)
          .drawColor(const ui.Color(0xFFFFEEFF), ui.BlendMode.src);
      final picture = recorder.endRecording();
      try {
        return await picture.toImage(2, 2);
      } finally {
        picture.dispose();
      }
    }))!;
    final started = <int>[];
    final photos = List.generate(8, (i) => _ControlledPhoto(i, started));
    final buffer = DiscoverPhotoBuffer();
    const config = ImageConfiguration.empty;
    try {
      buffer.warm(
          photos.take(1 + DiscoverPhotoBuffer.lookAhead).toList(), config);
      await tester.pump();
      expect(started, [0, 1, 2]);
      for (final photo in photos.take(6)) {
        photo.finish(frame);
        await tester.pump();
      }
      expect(started, [0, 1, 2, 3, 4, 5]);
      final cache = PaintingBinding.instance.imageCache;
      for (final photo in photos.take(6)) {
        expect(cache.statusForKey(photo).live, isTrue);
      }
      buffer.warm(photos.skip(2).take(6).toList(), config);
      await tester.pump();
      expect(started, [0, 1, 2, 3, 4, 5, 6, 7]);
      expect(cache.statusForKey(photos.first).live, isFalse);
      expect(cache.statusForKey(photos[2]).live, isTrue);
      photos[6].finish(frame);
      photos[7].finish(frame);
      await tester.pump();
      buffer.dispose();
      expect(cache.statusForKey(photos[7]).live, isFalse);
    } finally {
      buffer.dispose();
      frame.dispose();
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();
    }
  });
}
