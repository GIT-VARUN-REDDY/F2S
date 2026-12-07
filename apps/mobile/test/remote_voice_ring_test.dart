import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:pairzee/features/calls/call_screen.dart';
import 'package:pairzee/features/calls/remote_voice_ring.dart';

StatsReport inbound(Map<String, Object?> values, {String id = 'partner'}) =>
    StatsReport(id, 'inbound-rtp', 1, {'kind': 'audio', ...values});

void main() {
  test('reads only partner inbound audio, never local or video levels', () {
    final meter = InboundVoiceLevel();
    expect(
      meter.read([
        StatsReport('local', 'media-source', 1, {
          'kind': 'audio',
          'audioLevel': 1,
        }),
        inbound({'kind': 'video', 'audioLevel': 1}),
        inbound({'audioLevel': 0.12}),
      ]),
      0.12,
    );
    expect(
        meter.read([
          inbound({'audioLevel': double.nan})
        ]),
        0);
    expect(meter.read([]), 0);
  });

  test('derives RMS from energy deltas, not lifetime totals', () {
    final meter = InboundVoiceLevel();
    expect(
      meter.read([
        inbound({'totalAudioEnergy': 1, 'totalSamplesDuration': 10})
      ]),
      0,
    );
    expect(
      meter.read([
        inbound({'totalAudioEnergy': 1.01, 'totalSamplesDuration': 10.25}),
      ]),
      closeTo(0.2, 0.000001),
    );
    expect(
      meter.read([
        inbound({
          'audioLevel': 0.19,
          'totalAudioEnergy': 1.01,
          'totalSamplesDuration': 10.25,
        }),
      ]),
      0,
    );
    meter.reset();
    expect(
      meter.read([
        inbound({'totalAudioEnergy': 2, 'totalSamplesDuration': 11})
      ]),
      0,
    );
  });

  testWidgets('avatar is quiet for silence and animates only in an active call',
      (
    tester,
  ) async {
    var sample = 0.0;
    var reads = 0;
    Future<List<StatsReport>> stats() async {
      reads++;
      return [
        inbound({'audioLevel': sample})
      ];
    }

    Widget app(PairzeeCallPhase phase, {bool muted = false}) => MaterialApp(
          home: PairzeeCallScreen(
            phase: phase,
            partnerName: 'QA Two',
            video: false,
            elapsed: '0:30',
            remoteAudioStats: muted ? null : stats,
            onEnd: () {},
          ),
        );

    Future<bool> paintsRing() async {
      final paint = tester.widget<CustomPaint>(find
          .descendant(
            of: find.byType(RemoteVoiceRing),
            matching: find.byType(CustomPaint),
          )
          .first);
      final recorder = ui.PictureRecorder();
      paint.painter!.paint(Canvas(recorder), const Size.square(148));
      final picture = recorder.endRecording();
      final image = await picture.toImage(148, 148);
      try {
        final data =
            (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        return data.buffer.asUint32List().any((pixel) => pixel != 0);
      } finally {
        picture.dispose();
        image.dispose();
      }
    }

    await tester.pumpWidget(app(PairzeeCallPhase.connecting));
    await tester.pump(const Duration(milliseconds: 200));
    expect(reads, 0);

    await tester.pumpWidget(app(PairzeeCallPhase.active));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(reads, 1);
    expect(await tester.runAsync(paintsRing), isFalse);

    sample = 0.46;
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(await tester.runAsync(paintsRing), isTrue);

    sample = 0;
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(await tester.runAsync(paintsRing), isFalse);

    await tester.pumpWidget(app(PairzeeCallPhase.active, muted: true));
    final readsAtMute = reads;
    await tester.pump(const Duration(seconds: 1));
    expect(reads, readsAtMute);
    expect(find.byType(RemoteVoiceRing), findsNothing);
  });

  testWidgets('ignores a late sample after the displayed call disappears', (
    tester,
  ) async {
    final remote = Completer<List<StatsReport>>();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: RemoteVoiceRing(
            readStats: () => remote.future,
            colors: const [Colors.pink, Colors.purple],
            child: const SizedBox.square(dimension: 110),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(const SizedBox());
    remote.complete([
      inbound({'audioLevel': 0.4})
    ]);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}
