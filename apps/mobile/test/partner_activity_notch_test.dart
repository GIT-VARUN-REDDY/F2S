import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/pair/partner_activity_notch.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

class _TestApp extends AppState {
  (String, int)? opened;
  @override
  void openPairActivity(String pairId, int tab) {
    opened = (pairId, tab);
    activeTab = 1;
    setPairSubTab(tab);
  }

  void scope(String id) {
    user = UserMe.fromJson({'id': 'me', 'pairId': id, 'onboarded': true});
    pair = PairDto.fromJson({
      'id': id,
      'partner': {'id': 'partner'},
    }, 'me');
    setPairSubTab(0);
  }
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('private activity pulses and animation in ${brightness.name}',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final app = _TestApp()..socketConnected = true;
      app.scope('pair-1');
      final events = StreamController<Map<String, dynamic>>();
      final obscured = ValueNotifier(false);
      final frame = GlobalKey();
      addTearDown(app.dispose);
      addTearDown(obscured.dispose);
      addTearDown(events.close);
      await tester.pumpWidget(MaterialApp(
        theme: buildPairzeeTheme(brightness),
        home: RepaintBoundary(
          key: frame,
          child: Scaffold(
              body: Stack(children: [
            const Positioned(top: 25, left: 18, child: Text('Pairzee')),
            Positioned(
              top: 85,
              left: 12,
              right: 12,
              child: PartnerActivityNotch(
                appState: app,
                obscured: obscured,
                events: events.stream,
              ),
            ),
          ])),
        ),
      ));
      Future<void> emit(String kind,
          {String pair = 'pair-1',
          String from = 'partner',
          String source = 'device1',
          bool active = true}) async {
        events.add({
          'kind': kind,
          'pairId': pair,
          'from': from,
          'source': source,
          'active': active
        });
        await tester.pump();
        await tester.pumpAndSettle();
      }

      final drawing = find.text('Your pair is drawing');
      final watching = find.text('Your pair is watching YouTube');
      await emit('draw', pair: 'other-pair');
      await emit('draw', from: 'me');
      expect(drawing, findsNothing);
      await emit('draw');
      expect(drawing, findsOneWidget);
      expect(find.text('LIVE'), findsOneWidget);
      expect(tester.getRect(drawing).center.dx, inInclusiveRange(60, 255));
      expect(tester.takeException(), isNull);
      final output = Platform.environment['PAIRZEE_NOTCH_SCREEN_DIR'];
      if (output != null) {
        final boundary =
            frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          try {
            final bytes =
                await image.toByteData(format: ui.ImageByteFormat.png);
            await File('$output/notch-${brightness.name}.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }

      await tester.pump(const Duration(seconds: 3));
      await emit('draw');
      await tester.pump(const Duration(seconds: 3));
      expect(drawing, findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(drawing, findsNothing);
      await emit('draw');
      expect(drawing, findsOneWidget);
      await tester.tap(drawing);
      await tester.pumpAndSettle();
      expect(app.opened, ('pair-1', 2));
      expect(drawing, findsNothing);

      await emit('watch');
      expect(watching, findsOneWidget);
      await emit('watch', source: 'device2');
      await emit('watch', active: false);
      expect(watching, findsOneWidget);
      await emit('watch', source: 'device2', active: false);
      expect(watching, findsNothing);
      await emit('watch');
      await tester.tap(watching);
      await tester.pumpAndSettle();
      expect(app.opened, ('pair-1', 3));

      app.activeTab = 0;
      app.setPairSubTab(0);
      await tester.pumpAndSettle();
      expect(drawing, findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(watching, findsOneWidget);
      obscured.value = true;
      await tester.pumpAndSettle();
      expect(watching, findsNothing);
      obscured.value = false;
      await tester.pumpAndSettle();
      expect(watching, findsOneWidget);

      app.scope('pair-2');
      await tester.pumpAndSettle();
      expect(watching, findsNothing);
      await emit('watch');
      expect(watching, findsNothing);
      await emit('watch', pair: 'pair-2');
      expect(watching, findsOneWidget);
      await tester.pump(const Duration(seconds: 13));
      await tester.pumpAndSettle();
      expect(watching, findsNothing);
    });
  }
}
