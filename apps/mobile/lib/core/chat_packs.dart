import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

const _origin = 'https://pairzee.vercel.app/pack-media/v1';

const _mediaBytes = <String, int>{
  'mochi-bounce': 56946,
  'mochi-call': 10418,
  'mochi-comfort': 10556,
  'mochi-dream': 10454,
  'mochi-game': 10592,
  'mochi-heart': 10790,
  'mochi-hi': 10460,
  'mochi-hug': 10600,
  'mochi-joy': 10506,
  'mochi-kiss': 10450,
  'mochi-laugh': 10709,
  'mochi-lol': 57620,
  'mochi-oops': 9986,
  'mochi-pulse': 24646,
  'mochi-rain': 20644,
  'mochi-sad': 9911,
  'mochi-sleep': 10517,
  'mochi-thinking': 10505,
  'mochi-wave': 52497,
  'mochi-yay': 10738,
  'mochi-zzz': 24353,
};

class PairzeePackItem {
  const PairzeePackItem(this.id, this.label, this.symbol, {this.gif = false});

  final String id;
  final String label;
  final String symbol;
  final bool gif;
  String get fileName => '$id.${gif ? 'gif' : 'png'}';
  String get wireValue => gif ? '$_origin/$fileName' : id;
  bool get bundled => id == 'mochi-hi' || id == 'mochi-heart';
  String get builtinAsset => 'assets/chat_packs/$fileName';
}

class PairzeePack {
  const PairzeePack(this.title, this.items);
  final String title;
  final List<PairzeePackItem> items;
  int get downloadBytes => items.fold(0, (total, item) => total + (_mediaBytes[item.id] ?? 0));
}

const pairzeePacks = [
  PairzeePack('Starter', [
    PairzeePackItem('mochi-hi', 'Hi there', '👋'),
    PairzeePackItem('mochi-heart', 'A little love', '💗'),
  ]),
  PairzeePack('Happy', [
    PairzeePackItem('mochi-joy', 'So happy', '😊'),
    PairzeePackItem('mochi-yay', 'We did it', '🎉'),
  ]),
  PairzeePack('Low day', [
    PairzeePackItem('mochi-sad', 'Having a low day', '😢'),
    PairzeePackItem('mochi-comfort', 'Here for you', '🫂'),
  ]),
  PairzeePack('Romance', [
    PairzeePackItem('mochi-thinking', 'Thinking of you', '💭'),
    PairzeePackItem('mochi-kiss', 'Sending a kiss', '😘'),
  ]),
  PairzeePack('Funny', [
    PairzeePackItem('mochi-laugh', 'That got me', '😂'),
    PairzeePackItem('mochi-oops', 'Oops', '😅'),
  ]),
  PairzeePack('Goodnight', [
    PairzeePackItem('mochi-sleep', 'Sleep well', '🌙'),
    PairzeePackItem('mochi-dream', 'Sweet dreams', '✨'),
  ]),
  PairzeePack('Tiny Signals', [
    PairzeePackItem('mochi-call', 'Call me?', '📞'),
    PairzeePackItem('mochi-hug', 'Need a hug', '🤗'),
    PairzeePackItem('mochi-game', 'One more game?', '🎮'),
  ]),
  PairzeePack('Mochi in Motion', [
    PairzeePackItem('mochi-wave', 'Mochi waving', '👋', gif: true),
    PairzeePackItem('mochi-bounce', 'Happy bounce', '😊', gif: true),
    PairzeePackItem('mochi-pulse', 'Heartbeat', '💗', gif: true),
    PairzeePackItem('mochi-rain', 'Little raincloud', '🌧️', gif: true),
    PairzeePackItem('mochi-lol', 'Mochi giggle', '😂', gif: true),
    PairzeePackItem('mochi-zzz', 'Mochi falling asleep', '🌙', gif: true),
  ]),
];

Iterable<PairzeePackItem> get pairzeePackItems =>
    pairzeePacks.expand((pack) => pack.items);

PairzeePackItem? pairzeePackItemForMessage(String kind, String value) {
  if (kind != 'sticker' && kind != 'gif') return null;
  // Server-supplied text is not authorization to fetch an arbitrary URL.
  for (final item in pairzeePackItems) {
    if (item.gif == (kind == 'gif') && item.wireValue == value) return item;
  }
  return null;
}

class PairzeePackStore {
  PairzeePackStore._();
  static final instance = PairzeePackStore._();
  static const maxItemBytes = 256 * 1024;
  final _pending = <String, Future<File>>{};

  Future<Directory> _directory() async {
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}/chat-packs-v1').create(recursive: true);
  }

  Future<File> _file(PairzeePackItem item) async {
    final dir = await _directory();
    return File('${dir.path}/${item.fileName}');
  }

  Future<bool> installed(PairzeePack pack) async {
    if (pack.items.every((item) => item.bundled)) return true;
    for (final item in pack.items.where((item) => !item.bundled)) {
      if (!await (await _file(item)).exists()) return false;
    }
    return true;
  }

  Future<int> storedBytes(PairzeePack pack) async {
    var total = 0;
    for (final item in pack.items.where((item) => !item.bundled)) {
      final f = await _file(item);
      if (await f.exists()) total += await f.length();
    }
    return total;
  }

  Future<void> install(PairzeePack pack) async {
    for (final item in pack.items.where((item) => !item.bundled)) {
      await obtain(item);
    }
  }

  Future<void> remove(PairzeePack pack) async {
    for (final item in pack.items.where((item) => !item.bundled)) {
      final pending = _pending[item.id];
      if (pending != null) {
        try {
          await pending;
        } on Exception {
          // A failed fetch does not leave a final file.
        }
      }
      final f = await _file(item);
      if (await f.exists()) await f.delete();
    }
  }

  Future<File> obtain(PairzeePackItem item) {
    if (!pairzeePackItems.contains(item) || item.bundled) {
      return Future.error(ArgumentError('Unknown downloadable sticker'));
    }
    return _pending.putIfAbsent(item.id, () => _obtain(item).whenComplete(() {
      _pending.remove(item.id);
    }));
  }

  Future<File> _obtain(PairzeePackItem item) async {
    final file = await _file(item);
    if (await file.exists() && await file.length() <= maxItemBytes) return file;
    final tmp = File('${file.path}.part');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.getUrl(Uri.parse('$_origin/${item.fileName}'));
      request.followRedirects = false;
      final response = await request.close().timeout(const Duration(seconds: 10));
      if (response.statusCode != HttpStatus.ok ||
          response.contentLength > maxItemBytes ||
          response.headers.contentType?.mimeType != (item.gif ? 'image/gif' : 'image/png')) {
        throw const FormatException('Pack file is unavailable');
      }
      final bytes = <int>[];
      await for (final part in response.timeout(const Duration(seconds: 8))) {
        if (bytes.length + part.length > maxItemBytes) {
          throw const FormatException('Pack file is too large');
        }
        bytes.addAll(part);
      }
      final tag = item.gif ? const [71,73,70,56] : const [137,80,78,71,13,10,26,10];
      if (bytes.length < tag.length ||
          List.generate(tag.length, (i) => bytes[i] == tag[i]).contains(false)) {
        throw const FormatException('Invalid pack image');
      }
      await tmp.writeAsBytes(bytes, flush: true);
      if (await file.exists()) await file.delete();
      return await tmp.rename(file.path);
    } finally {
      client.close(force: true);
      if (await tmp.exists()) await tmp.delete();
    }
  }
}
