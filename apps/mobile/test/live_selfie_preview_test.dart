import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/profile/live_selfie_screen.dart';

void main() {
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  CameraImage frame({bool truncated = false}) {
    // A 4 x 2 YUV frame, with two Y padding bytes per row and interleaved
    // chroma steps. This is synthetic, not a picture of a person.
    // ignore: deprecated_member_use
    return CameraImage.fromPlatformData({
      'format': 35,
      'width': 4,
      'height': 2,
      'planes': [
        {
          'bytes': Uint8List.fromList(
            truncated ? [16] : [16, 40, 64, 88, 255, 255, 112, 136, 160, 184, 255, 255],
          ),
          'bytesPerRow': 6,
          'bytesPerPixel': 1,
        },
        for (var i = 0; i < 2; i++)
          {
            'bytes': Uint8List.fromList([128, 255, 128, 255]),
            'bytesPerRow': 4,
            'bytesPerPixel': 2,
          },
      ],
    });
  }

  List<int> red(Uint8List rgba) =>
      [for (var i = 0; i < rgba.length; i += 4) rgba[i]];

  test('preview mirrors each row and ignores row and chroma padding', () {
    final input = frame();
    final before = input.planes.first.bytes.toList();
    final preview = buildSelfiePreview(input, 0);
    expect((preview.width, preview.height), (4, 2));
    expect(red(preview.pixels), [84, 56, 28, 0, 196, 168, 140, 112]);
    expect(input.planes.first.bytes, before);
  });

  test('portrait camera preview rotates before mirroring', () {
    final portrait = buildSelfiePreview(frame(), 90);
    expect((portrait.width, portrait.height), (2, 4));
    expect(red(portrait.pixels), [0, 112, 28, 140, 56, 168, 84, 196]);
    final reversed = buildSelfiePreview(frame(), 270);
    expect(red(reversed.pixels), [196, 84, 168, 56, 140, 28, 112, 0]);
  });

  test('truncated preview frames are not treated as valid', () {
    expect(() => buildSelfiePreview(frame(truncated: true), 90), throwsRangeError);
  });
}
