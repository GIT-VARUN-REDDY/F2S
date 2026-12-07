import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/calls/ringing_avatar_waves.dart';

const _capture = ValueKey('ring capture');

Widget _ring({bool reducedMotion = false}) => MediaQuery(
      data: MediaQueryData(disableAnimations: reducedMotion),
      child: Center(
        child: RepaintBoundary(
          key: _capture,
          child: ColoredBox(
            color: Colors.black,
            child: SizedBox.square(
              dimension: 160,
              child: Center(
                child: RingingAvatarWaves(
                  colors: const [Colors.pinkAccent, Colors.purpleAccent],
                  child: const SizedBox.square(dimension: 80),
                ),
              ),
            ),
          ),
        ),
      ),
    );

Future<Uint8List> _pixels(WidgetTester tester) async {
  final boundary =
      tester.renderObject<RenderRepaintBoundary>(find.byKey(_capture));
  return (await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final bytes =
          (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
      return Uint8List.fromList(bytes.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  }))!;
}

void main() {
  testWidgets('rings expand around the avatar without changing its size',
      (tester) async {
    await tester.pumpWidget(_ring());
    final wave = find.byType(RingingAvatarWaves);
    expect(tester.getSize(wave), const Size.square(80));
    final first = await _pixels(tester);
    await tester.pump(const Duration(milliseconds: 375));
    final next = await _pixels(tester);
    expect(next, isNot(orderedEquals(first)));
    expect(tester.getSize(wave), const Size.square(80));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('reduced motion displays visible but stationary halos',
      (tester) async {
    await tester.pumpWidget(_ring(reducedMotion: true));
    final first = await _pixels(tester);
    await tester.pump(const Duration(milliseconds: 900));
    final next = await _pixels(tester);
    expect(next, orderedEquals(first));
    expect(
        Iterable<int>.generate(first.length ~/ 4)
            .any((index) => first[index * 4] != 0),
        isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
