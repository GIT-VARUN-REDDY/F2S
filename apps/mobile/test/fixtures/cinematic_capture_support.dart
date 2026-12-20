import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

/// Captures use an isolated, already-synced empty live room, not a real socket.
class CaptureRoomSocket extends Fake implements io.Socket {
  @override
  bool get connected => true;

  @override
  void emit(String event, [dynamic data]) {}

  @override
  void emitWithAck(String event, dynamic data,
      {Function? ack, bool binary = false}) {
    ack?.call({'ok': true, 'data': <String, dynamic>{}});
  }
}

Future<void> loadCaptureEmoji() async {
  final file = File(Platform.environment['PAIRZEE_EMOJI_FONT'] ??
      '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
  if (!file.existsSync()) return;
  final font = FontLoader('Noto Color Emoji')
    ..addFont(file.readAsBytes().then(ByteData.sublistView));
  await font.load();
}

/// Resolve the real widgets' ImageProviders on the engine clock, then check
/// their actual RawImage frames. A constructed Image alone proves nothing.
Future<void> settleCinematicArt(
    WidgetTester tester, Set<String> assetNames) async {
  for (final asset in assetNames) {
    final finder = find.byWidgetPredicate((widget) {
      if (widget is! Image) return false;
      final provider = widget.image;
      final base = provider is ResizeImage ? provider.imageProvider : provider;
      return base is AssetImage && base.assetName == asset;
    });
    expect(finder, findsWidgets, reason: asset);
    final images = finder.evaluate().toList();
    await tester.runAsync(() async {
      for (final element in images) {
        Object? failure;
        await precacheImage((element.widget as Image).image, element,
            onError: (error, _) => failure = error);
        expect(failure, isNull, reason: asset);
      }
    });
    await tester.pump();
    expect(
      find.descendant(
        of: finder,
        matching: find.byWidgetPredicate((widget) =>
            widget is RawImage && (widget.image?.width ?? 0) > 0),
      ),
      findsWidgets,
      reason: 'A decoded image frame must be painted for $asset',
    );
  }
}
