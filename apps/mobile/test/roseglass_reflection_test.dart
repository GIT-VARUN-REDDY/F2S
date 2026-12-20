import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/theme/roseglass_art.dart';

const _width = 240;
const _height = 60;
const _size = Size(240, 60);
const _radius = 17.0;
const _fill = Color(0xFFF4D9F2);
const _darkFill = Color(0xFF35283D);

Future<List<int>> _render(
  Color fill,
  void Function(Canvas, Size) paint, {
  String? previewSuffix,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(Offset.zero & _size, Paint()..color = fill);
  paint(canvas, _size);
  final picture = recorder.endRecording();
  final image = await picture.toImage(_width, _height);
  try {
    final output = Platform.environment['PAIRZEE_RIM_RENDER'];
    if (output != null && previewSuffix != null) {
      final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      File('$output-$previewSuffix.png')
          .writeAsBytesSync(png.buffer.asUint8List());
    }
    return (await image.toByteData())!.buffer.asUint8List();
  } finally {
    image.dispose();
    picture.dispose();
  }
}

// Compare against the old dark rim in the same rasterizer rather than using
// a pixel-perfect golden that can vary by platform.
void _paintOriginalDark(Canvas canvas, Size size, bool bright) {
  final rect = Offset.zero & size;
  canvas.save();
  canvas
      .clipRRect(RRect.fromRectAndRadius(rect, const Radius.circular(_radius)));
  void glint(Offset offset, double scale, Color color) {
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.radial(
          offset,
          size.height * scale,
          [color, Colors.transparent],
          const [0, 1],
        ),
    );
  }

  glint(Offset(size.width * .21, -size.height * .13), .65,
      Colors.white.withValues(alpha: bright ? .36 : .19));
  glint(Offset(size.width * .91, size.height * 1.12), .55,
      const Color(0xFFD7A7FF).withValues(alpha: .19));
  canvas.restore();
}

void main() {
  for (final bright in [false, true]) {
    test('Light glass glints only brighten their fill (bright: $bright)',
        () async {
      final rgba = await _render(
        _fill,
        RoseglassRim(radius: _radius, dark: false, bright: bright).paint,
        previewSuffix: bright ? 'light' : null,
      );
      var darkestDelta = 0;
      var brightestDelta = 0;
      for (var index = 0; index < rgba.length; index += 4) {
        final delta = rgba[index] +
            rgba[index + 1] +
            rgba[index + 2] -
            (0xF4 + 0xD9 + 0xF2);
        if (delta < darkestDelta) darkestDelta = delta;
        if (delta > brightestDelta) brightestDelta = delta;
      }
      expect(darkestDelta, greaterThanOrEqualTo(-1));
      expect(brightestDelta, greaterThan(5), reason: 'Retain pale reflections');
    });

    test('Dark glass keeps only a restrained tinted edge (bright: $bright)',
        () async {
      final expected = await _render(
        _darkFill,
        (canvas, size) => _paintOriginalDark(canvas, size, bright),
        previewSuffix: bright ? 'dark-before' : null,
      );
      final actual = await _render(
        _darkFill,
        RoseglassRim(radius: _radius, dark: true, bright: bright).paint,
        previewSuffix: bright ? 'dark-after' : null,
      );
      int peakLift(List<int> bytes) {
        var maxLift = 0;
        for (var index = 0; index < bytes.length; index += 4) {
          final x = (index ~/ 4) % _width;
          final y = (index ~/ 4) ~/ _width;
          // The thin specular stroke is intentional; check the interior body.
          if (x < 2 || y < 2 || x >= _width - 2 || y >= _height - 2) continue;
          final lift = bytes[index] + bytes[index + 1] + bytes[index + 2] -
              (0x35 + 0x28 + 0x3D);
          if (lift > maxLift) maxLift = lift;
        }
        return maxLift;
      }

      for (final corner in [0, (_width - 1) * 4, (_height - 1) * _width * 4]) {
        expect(actual.sublist(corner, corner + 4), [0x35, 0x28, 0x3D, 0xFF]);
      }
      final oldLift = peakLift(expected);
      final newLift = peakLift(actual);
      expect(newLift, greaterThan(3), reason: 'Keep a small tinted rim');
      expect(newLift, lessThanOrEqualTo(40), reason: 'No bright white halo');
      expect(newLift, lessThan(oldLift ~/ 2));
    });
  }
}
