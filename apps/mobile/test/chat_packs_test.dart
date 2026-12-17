import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/chat_packs.dart';

void main() {
  test('only exact first-party GIF URLs can load', () {
    final gif = pairzeePackItems.firstWhere((item) => item.gif);
    expect(pairzeePackItemForMessage('gif', gif.wireValue), same(gif));
    expect(pairzeePackItemForMessage('gif', 'https://other.example/a.gif'), isNull);
    expect(pairzeePackItemForMessage('gif', '${gif.wireValue}?track=1'), isNull);
    expect(pairzeePackItemForMessage('sticker', gif.wireValue), isNull);
  });

  test('starter works offline, optional packs have bounded known sizes', () {
    final starter = pairzeePacks.first;
    expect(starter.items.every((item) => item.bundled), isTrue);
    expect(pairzeePackItems.where((item) => item.gif).length, 6);
    for (final pack in pairzeePacks) {
      expect(pack.downloadBytes, greaterThan(0));
      expect(pack.downloadBytes, lessThan(256 * 1024));
    }
    expect(pairzeePackItemForMessage('sticker', 'mochi-hi')!.bundled, isTrue);
    expect(pairzeePackItemForMessage('sticker', '../../secret'), isNull);
  });
}
