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
    // Asset decoding and the selective color worker are real asynchronous
    // engine operations. Alternate real I/O time with the widget-test clock
    // so no pending image future waits on a paused FakeAsync zone.
    final painted = find.descendant(
      of: finder,
      matching: find.byWidgetPredicate((widget) =>
          widget is RawImage && (widget.image?.width ?? 0) > 0),
    );
    for (var attempt = 0; attempt < 120 && painted.evaluate().isEmpty; attempt++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.takeException(), isNull, reason: asset);
    }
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
