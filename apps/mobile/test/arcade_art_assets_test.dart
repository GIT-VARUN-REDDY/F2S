import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every arcade and welcome illustration is bundled and decodes',
      () async {
    expect(kGames.length, 9);
    expect(kGames.map((game) => game.id).toSet(), hasLength(9));
    expect(kGames.map((game) => game.coverAsset).toSet(), hasLength(9));
    var bytes = 0;
    for (final asset in [
      ...kGames.map((game) => game.coverAsset),
      'assets/art/welcome.webp',
      'assets/art/pair-space.webp',
    ]) {
      final data = await rootBundle.load(asset);
      bytes += data.lengthInBytes;
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      ));
      final frame = (await codec.getNextFrame()).image;
      expect(frame.width, inInclusiveRange(400, 700));
      expect(frame.height, inInclusiveRange(270, 500));
      frame.dispose();
      codec.dispose();
    }
    expect(bytes, lessThan(240 * 1024));
    expect(pairzeeGameMeta('pong')?.label, 'Paddle Rally');
    expect(pairzeeGameMeta('battleship')?.label, 'Fleet Hunt');
    expect(pairzeeGameMeta('unknown'), isNull);
  });
}
