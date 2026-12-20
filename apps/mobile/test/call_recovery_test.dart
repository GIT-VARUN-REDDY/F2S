import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/features/calls/call_overlay.dart';
import 'package:pairzee/features/calls/call_screen.dart';
import 'package:pairzee/features/calls/call_signal_queue.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

class _QueuedCallState extends AppState {
  Map<String, dynamic>? queued = {'mode': 'audio'};
  @override
  Map<String, dynamic>? takeIncomingCall() {
    final current = queued;
    queued = null;
    return current;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('early offer and ICE wait for the local peer and apply in order',
      () async {
    final errors = <Object>[];
    final received = <String>[];
    final blocked = Completer<void>();
    final signals = CallSignalQueue(onError: (e, _) => errors.add(e));
    signals.add({'kind': 'offer'});
    signals.add({'kind': 'candidate', 'index': 1});
    await signals.idle;
    expect(received, isEmpty);
    signals.ready((s) async {
      if (s['kind'] == 'offer') {
        received.add('offer start');
        await blocked.future;
        received.add('offer ready');
      } else {
        received.add('candidate ${s['index']}');
      }
    });
    await Future<void>.delayed(Duration.zero);
    signals.add({'kind': 'candidate', 'index': 2});
    expect(received, ['offer start']);
    blocked.complete();
    await signals.idle;
    expect(
        received, ['offer start', 'offer ready', 'candidate 1', 'candidate 2']);
    expect(errors, isEmpty);
  });

  test('ending a call discards pending and late signaling', () async {
    final received = <String>[];
    final blocked = Completer<void>();
    final signals = CallSignalQueue(onError: (e, _) => fail('$e'));
    signals.ready((s) async {
      received.add(s['kind'] as String);
      await blocked.future;
    });
    signals.add({'kind': 'offer'});
    await Future<void>.delayed(Duration.zero);
    signals.add({'kind': 'candidate'});
    signals.close();
    signals.add({'kind': 'answer'});
    blocked.complete();
    await signals.idle;
    expect(received, ['offer']);
  });

  setUpAll(() async {
    final artifact = File(Platform.resolvedExecutable).parent.parent.parent;
    final fonts = '${artifact.path}/material_fonts';
    if (!File('$fonts/Roboto-Regular.ttf').existsSync()) return;
    final roboto = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium', 'Bold', 'Black']) {
      roboto.addFont(File('$fonts/Roboto-$weight.ttf')
          .readAsBytes()
          .then(ByteData.sublistView));
    }
    await roboto.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(File('$fonts/MaterialIcons-Regular.otf')
          .readAsBytes()
          .then(ByteData.sublistView));
    await icons.load();
  });

  testWidgets('a call waiting before the overlay mounted can be declined',
      (tester) async {
    final app = _QueuedCallState();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Stack(children: [CallOverlay(appState: app)])),
    ));
    await tester.pump();
    expect(find.text('Incoming voice call'), findsOneWidget);
    expect(app.queued, isNull);
    await tester.drag(
      find.byKey(const ValueKey('incoming-call-handle')),
      const Offset(-240, 0),
    );
    await tester.pump();
    expect(find.text('Incoming voice call'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('call UI shows all states and the matching actions on a phone',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const phases = [
      ('01-outgoing', PairzeeCallPhase.outgoing, 'Calling…'),
      ('02-incoming', PairzeeCallPhase.incoming, 'Incoming video call'),
      ('03-preparing', PairzeeCallPhase.preparing, 'Starting camera and mic…'),
      (
        '04-connecting',
        PairzeeCallPhase.connecting,
        'Connecting audio and video…'
      ),
      ('05-in-call', PairzeeCallPhase.active, '0:14'),
      ('06-reconnecting', PairzeeCallPhase.reconnecting, 'Reconnecting…'),
    ];
    final view = GlobalKey();
    int accepted = 0, ended = 0, muted = 0;
    for (final (label, phase, status) in phases) {
      await tester.pumpWidget(RepaintBoundary(
        key: view,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildPairzeeTheme(
            Platform.environment['PAIRZEE_CALL_LIGHT_CAPTURE'] == '1'
                ? Brightness.light
                : Brightness.dark,
          ),
          home: PairzeeCallScreen(
            phase: phase,
            partnerName: 'Nila',
            video: true,
            elapsed: '0:14',
            onEnd: () => ended++,
            onAccept: () => accepted++,
            onMute: () => muted++,
            onCamera: () {},
            onSwitchCamera: () {},
            onSpeaker: () {},
            onMinimize: () {},
          ),
        ),
      ));
      if (phase == PairzeeCallPhase.outgoing ||
          phase == PairzeeCallPhase.incoming) {
        await tester.pump(const Duration(milliseconds: 350));
      } else {
        await tester.pumpAndSettle();
      }
      expect(find.text(status), findsOneWidget);
      expect(find.text('Nila'), findsOneWidget);
      final output = Platform.environment['PAIRZEE_CALL_SCREENSHOTS'];
      if (output != null) {
        await tester.runAsync(() async {
          final boundary =
              view.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 2);
          try {
            final bytes =
                await image.toByteData(format: ui.ImageByteFormat.png);
            await Directory(output).create(recursive: true);
            await File('$output/$label.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }
      if (phase == PairzeeCallPhase.outgoing) {
        await tester.tap(find.byTooltip('Cancel call'));
      } else if (phase == PairzeeCallPhase.incoming) {
        await tester.drag(
          find.byKey(const ValueKey('incoming-call-handle')),
          const Offset(240, 0),
        );
      } else if (phase == PairzeeCallPhase.active) {
        await tester.tap(find.byTooltip('Mute'));
      }
      expect(tester.takeException(), isNull);
    }
    expect([accepted, ended, muted], [1, 1, 1]);

    tester.view.physicalSize = const Size(320, 600);
    await tester.pumpWidget(MaterialApp(
      theme: buildPairzeeTheme(Brightness.dark),
      home: PairzeeCallScreen(
        phase: PairzeeCallPhase.active,
        partnerName: 'A very long partner name for a small phone',
        video: false,
        elapsed: '0:22',
        onEnd: () {},
        onMute: () {},
        onSpeaker: () {},
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Pairzee  /  Voice call'), findsOneWidget);
    expect(find.text('Camera off'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
