import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/admin/admin_screen.dart';
import 'package:pairzee/features/calls/call_alert_access.dart';
import 'package:pairzee/features/calls/call_screen.dart';
import 'package:pairzee/features/notifications/notifications_sheet.dart';
import 'package:pairzee/theme/pairzee_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    final artifacts = File(Platform.resolvedExecutable).parent.parent.parent;
    final fonts = Platform.environment['PAIRZEE_SCREENSHOT_FONT_DIR'] ??
        '${artifacts.path}/material_fonts';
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

  for (final brightness in Brightness.values) {
    testWidgets('system screens fit at 320dp, ${brightness.name}',
        (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      SharedPreferences.setMockInitialValues({});
      final boundaryKey = GlobalKey();
      Future<void> show(Widget child, {double scale = 1.15}) async {
        await tester.pumpWidget(RepaintBoundary(
          key: boundaryKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildPairzeeTheme(brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(scale),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: child,
          ),
        ));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
      }

      Future<void> capture(String label) async {
        await tester.pump();
        expect(tester.takeException(), isNull, reason: label);
        final output = Platform.environment['PAIRZEE_SYSTEM_SCREENSHOTS'];
        if (output == null) return;
        await tester.runAsync(() async {
          final boundary = boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 2);
          try {
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            await Directory(output).create(recursive: true);
            await File('$output/${brightness.name}-$label.png')
                .writeAsBytes(data!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }

      var answered = 0;
      await show(PairzeeCallScreen(
        phase: PairzeeCallPhase.incoming,
        partnerName: 'Nila',
        video: false,
        elapsed: '',
        onEnd: () {},
        onAccept: () => answered++,
      ));
      expect(find.text('Incoming voice call'), findsOneWidget);
      await capture('incoming-voice');
      final handle = find.byKey(const ValueKey('incoming-call-handle'));
      final decline = await tester.startGesture(tester.getCenter(handle));
      await decline.moveBy(const Offset(-100, 0));
      await capture('incoming-swipe-decline');
      await decline.cancel();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 250));
      final accept = await tester.startGesture(tester.getCenter(handle));
      await accept.moveBy(const Offset(100, 0));
      await capture('incoming-swipe-accept');
      expect(answered, 0);
      await accept.moveBy(const Offset(140, 0));
      await accept.up();
      expect(answered, 1);

      var shareTaps = 0;
      await show(PairzeeCallScreen(
        phase: PairzeeCallPhase.active,
        partnerName: 'Nila',
        video: true,
        elapsed: '0:27',
        remoteVideo: const ColoredBox(color: Color(0xFFF5DDB0)),
        localVideo: const ColoredBox(color: Color(0xFF7E576F)),
        onEnd: () {},
        onMute: () {},
        onCamera: () {},
        onSpeaker: () {},
        onShareScreen: () => shareTaps++,
        onSwitchCamera: () {},
        onMinimize: () {},
      ));
      for (final control in [
        'Mute',
        'Camera off',
        'Flip camera',
        'Share screen',
        'End call'
      ]) {
        expect(tester.getSize(find.byTooltip(control)).shortestSide,
            greaterThanOrEqualTo(48),
            reason: control);
        expect(
            find.byKey(ValueKey('call-action-fill-$control')), findsOneWidget);
      }
      final row = find.byKey(const ValueKey('call-actions-row'));
      expect(row, findsOneWidget);
      expect(
        find.ancestor(of: row, matching: find.byType(DecoratedBox)),
        findsNothing,
        reason: 'The entire call toolbar must sit directly on the video.',
      );
      expect(find.byKey(const ValueKey('call-action-fill-End call')),
          findsOneWidget);
      final mutePillHeight = tester
          .getSize(find.byKey(const ValueKey('call-action-fill-Mute')))
          .height;
      expect(
        tester
            .getSize(
                find.byKey(const ValueKey('call-action-fill-Share screen')))
            .height,
        mutePillHeight,
      );
      expect(find.byTooltip('Earpiece'), findsNothing);
      expect(find.byTooltip('Speaker'), findsNothing);
      final timer = find.byKey(const ValueKey('video-call-header-timer'));
      final trailing = find.byKey(const ValueKey('call-header-trailing'));
      expect(find.descendant(of: trailing, matching: timer), findsOneWidget);
      expect(tester.widget<Text>(timer).style?.fontSize, 11);
      await capture('active-video-mock-feeds');
      await tester.tap(find.byTooltip('Share screen'));
      expect(shareTaps, 1);

      await show(Scaffold(
          body: PairzeeMinimizedCall(
        partnerName: 'Nila',
        status: '0:27',
        video: false,
        onRestore: () {},
      )));
      expect(find.byTooltip('Return to call'), findsOneWidget);
      await capture('minimized-voice');

      await show(Scaffold(
          body: CallAlertAccess(
        readNotifications: () async => false,
        readAccess: () async => false,
      )));
      expect(find.text('Allow notifications'), findsOneWidget);
      await capture('alerts-permission');

      final at = DateTime.now().toIso8601String();
      final app = AppState(
          loadCurrentNotifications: () async => (
                unread: 2,
                items: [
                  NotificationDto(
                    id: 'request',
                    type: 'pair_request',
                    readAt: null,
                    createdAt: at,
                    actor: const {'name': 'Aria'},
                    data: const {
                      'requestId': 'aria-request',
                      'message': 'Up for chess?'
                    },
                  ),
                  NotificationDto(
                    id: 'game',
                    type: 'game_invite',
                    readAt: null,
                    createdAt: at,
                    actor: const {'name': 'Nila'},
                    data: const {'game': 'chess'},
                  ),
                ],
              ))
        ..user = UserMe.fromJson({'id': 'fixture'});
      addTearDown(app.dispose);
      await show(
          Builder(
              builder: (context) => Scaffold(
                    body: TextButton(
                      onPressed: () =>
                          unawaited(showNotificationsSheet(context, app)),
                      child: const Text('Open inbox'),
                    ),
                  )),
          scale: 1.35);
      await tester.tap(find.text('Open inbox'));
      await tester.pumpAndSettle();
      final summary = find.byKey(const ValueKey('notification-inbox-summary'));
      final expiry = find.text('Notifications expire after 24 hours.');
      final unread = find.text('2 unread');
      expect(summary, findsOneWidget);
      expect(expiry, findsOneWidget);
      expect(unread, findsOneWidget);
      expect(tester.getRect(expiry).overlaps(tester.getRect(unread)), isFalse);
      expect(find.text('Invite expired or unavailable'), findsOneWidget);
      await capture('notification-inbox');
      await tester.tap(find.text('Alert settings'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Close notifications'));
      await tester.pumpAndSettle();

      await show(AdminScreen(
        appState: app,
        readAnalytics: () async => {
          'liveUsers': 18,
          'totalUsers': 150,
          'newUsers': 24,
          'activeToday': 31,
          'opens': 82,
          'day1': {'eligible': 18, 'returned': 9},
          'day7': <String, dynamic>{},
        },
        readVerifications: () async => const [],
        readReports: () async => const [],
      ));
      expect(find.text('Live users'), findsOneWidget);
      expect(find.text('50.0% (9/18)'), findsOneWidget);
      await capture('moderator-overview');
      await tester.scrollUntilVisible(
          find.text('No open safety reports.'), 120);
      expect(find.text('No pending selfie verifications.'), findsOneWidget);
      await capture('moderator-queues');
      // Dispose the moderator's periodic refresh within this test.
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
