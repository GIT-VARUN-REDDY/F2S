import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/calls/call_screen.dart';

const _local = ValueKey('test-local-texture');
const _remote = ValueKey('test-remote-texture');

Widget _call({
  bool cameraOn = true,
  bool reduceMotion = false,
  VoidCallback? onEnd,
  EdgeInsets safeInsets = EdgeInsets.zero,
}) =>
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: reduceMotion,
          padding: safeInsets,
          viewPadding: safeInsets,
        ),
        child: child!,
      ),
      home: PairzeeCallScreen(
        phase: PairzeeCallPhase.active,
        partnerName: 'QA Two',
        video: true,
        elapsed: '0:30',
        cameraOn: cameraOn,
        localVideo: const ColoredBox(key: _local, color: Colors.red),
        remoteVideo: const ColoredBox(key: _remote, color: Colors.blue),
        onEnd: onEnd ?? () {},
        onMinimize: () {},
      ),
    );

void _view(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
}

void main() {
  testWidgets('swap resizes the same local and remote video textures', (
    tester,
  ) async {
    _view(tester, const Size(390, 720));
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_call());

    expect(tester.getSize(find.byKey(_remote)), const Size(390, 720));
    final previewSize = tester.getSize(find.byKey(_local));
    expect(previewSize.width, lessThan(110));
    final local = tester.element(find.byKey(_local));
    final remote = tester.element(find.byKey(_remote));

    await tester.tap(find.byTooltip('Show yourself full screen'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 115));
    final mid = tester.getSize(find.byKey(_local));
    expect(mid.width, greaterThan(previewSize.width));
    expect(mid.width, lessThan(390));
    await tester.pumpAndSettle();

    expect(tester.getSize(find.byKey(_local)), const Size(390, 720));
    expect(tester.getSize(find.byKey(_remote)), previewSize);
    expect(tester.element(find.byKey(_local)), same(local));
    expect(tester.element(find.byKey(_remote)), same(remote));

    await tester.tap(find.byTooltip('Show QA Two full screen'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byKey(_remote)), const Size(390, 720));
    expect(tester.getSize(find.byKey(_local)), previewSize);
    expect(tester.takeException(), isNull);
  });

  testWidgets('camera off restores the partner view without a motion delay', (
    tester,
  ) async {
    _view(tester, const Size(568, 320));
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_call(reduceMotion: true));
    await tester.tap(find.byTooltip('Show yourself full screen'));
    await tester.pump();
    expect(tester.getSize(find.byKey(_local)), const Size(568, 320));
    await tester.pumpWidget(_call(cameraOn: false, reduceMotion: true));
    expect(find.byKey(_local), findsNothing);
    expect(find.byTooltip('Show yourself full screen'), findsNothing);
    expect(tester.getSize(find.byKey(_remote)), const Size(568, 320));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'fullscreen preview follows touch and snaps to four safe corners',
    (tester) async {
      _view(tester, const Size(390, 720));
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        _call(safeInsets: const EdgeInsets.fromLTRB(5, 28, 12, 19)),
      );
      final drag = find.byKey(const ValueKey('call-video-preview-drag'));
      final start = tester.getRect(drag);
      final local = tester.element(find.byKey(_local));
      final remote = tester.element(find.byKey(_remote));

      // Drop between corners. The preview tracks the drag immediately, then
      // animates the rest of the way when the finger lifts.
      final gesture = await tester.startGesture(start.center);
      await gesture.moveBy(const Offset(-175, 195));
      await tester.pump();
      final underFinger = tester.getRect(drag);
      expect(underFinger.topLeft, start.topLeft + const Offset(-175, 195));
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.getRect(drag).left, lessThan(underFinger.left));
      expect(tester.getRect(drag).left, greaterThan(21));
      await tester.pumpAndSettle();

      final bottomLeft = tester.getRect(drag);
      expect(bottomLeft.left, 21);
      expect(bottomLeft.bottom, lessThan(701));
      expect(bottomLeft.top, greaterThan(start.top));
      expect(tester.getSize(find.byKey(_remote)), const Size(390, 720));

      await tester.drag(drag, const Offset(200, -15));
      await tester.pumpAndSettle();
      final bottomRight = tester.getRect(drag);
      expect(bottomRight.right, start.right);
      expect(bottomRight.top, bottomLeft.top);

      await tester.drag(drag, const Offset(-30, -225));
      await tester.pumpAndSettle();
      expect(tester.getRect(drag), start);

      await tester.drag(drag, const Offset(-195, 15));
      await tester.pumpAndSettle();
      final topLeft = tester.getRect(drag);
      expect(topLeft.left, bottomLeft.left);
      expect(topLeft.top, start.top);
      await tester.tap(drag);
      await tester.pumpAndSettle();
      expect(tester.getRect(drag), topLeft);
      expect(tester.getSize(find.byKey(_local)), const Size(390, 720));
      expect(tester.element(find.byKey(_local)), same(local));
      expect(tester.element(find.byKey(_remote)), same(remote));

      _view(tester, const Size(640, 360));
      await tester.pumpAndSettle();
      final rotated = tester.getRect(drag);
      expect(rotated.left, topLeft.left);
      expect(rotated.top, greaterThanOrEqualTo(28));
      expect(rotated.bottom, lessThanOrEqualTo(341));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
      'tap fades call controls and glides the same preview to its corner', (
    tester,
  ) async {
    _view(tester, const Size(390, 720));
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var ended = 0;
    await tester.pumpWidget(_call(onEnd: () => ended++));
    final chrome = find.byKey(const ValueKey('call-control-chrome'));
    final fade = find.descendant(
      of: chrome,
      matching: find.byType(FadeTransition),
    );
    double opacity() => tester.widget<FadeTransition>(fade.first).opacity.value;
    final end = find.byTooltip('End call');
    final endPosition = tester.getCenter(end);
    final local = tester.element(find.byKey(_local));
    final remote = tester.element(find.byKey(_remote));
    final preview = tester.getRect(find.byKey(_local));

    await tester.tapAt(const Offset(194, 360));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(opacity(), inExclusiveRange(0, 1));
    expect(tester.getRect(find.byKey(_local)).top,
        inExclusiveRange(10, preview.top));
    await tester.pumpAndSettle();
    expect(opacity(), 0);
    expect(find.bySemanticsLabel('Show video call controls'), findsOneWidget);
    final docked = tester.getRect(find.byKey(_local));
    expect(docked.top, 10);
    expect(docked.right, preview.right);
    expect(docked.size, preview.size);
    expect(tester.element(find.byKey(_local)), same(local));
    expect(tester.element(find.byKey(_remote)), same(remote));

    await tester.tapAt(docked.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    expect(tester.getRect(find.byKey(_local)).top,
        inExclusiveRange(10, preview.top));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(_local)), preview);
    expect(opacity(), 1);

    await tester.tapAt(const Offset(194, 360));
    await tester.pumpAndSettle();
    await tester.tapAt(endPosition);
    await tester.pumpAndSettle();
    expect(ended, 0);
    expect(opacity(), 1);
    expect(find.bySemanticsLabel('Hide video call controls'), findsOneWidget);

    await tester.tap(end);
    expect(ended, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden preview docks to chosen bottom corner and can reverse',
      (tester) async {
    _view(tester, const Size(390, 720));
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _call(safeInsets: const EdgeInsets.fromLTRB(5, 28, 12, 19)),
    );
    final drag = find.byKey(const ValueKey('call-video-preview-drag'));
    await tester.drag(drag, const Offset(-210, 230));
    await tester.pumpAndSettle();
    final normal = tester.getRect(find.byKey(_local));
    expect(normal.left, 21);
    await tester.tapAt(const Offset(194, 260));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 140));
    final between = tester.getRect(find.byKey(_local));
    expect(between.bottom, inExclusiveRange(normal.bottom, 691));
    await tester.tapAt(const Offset(194, 260));
    await tester.pump();
    expect(tester.getRect(find.byKey(_local)), between);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(_local)), normal);
    await tester.tapAt(const Offset(194, 260));
    await tester.pumpAndSettle();
    final dock = tester.getRect(find.byKey(_local));
    expect(dock.bottom, 691);
    expect(dock.left, normal.left);
    expect(tester.takeException(), isNull);
  });

  testWidgets('short landscape video still has distinct top and bottom', (
    tester,
  ) async {
    _view(tester, const Size(568, 320));
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_call(reduceMotion: true));
    final drag = find.byKey(const ValueKey('call-video-preview-drag'));
    final topRight = tester.getRect(drag);
    await tester.drag(drag, const Offset(0, 92));
    await tester.pump();
    final bottomRight = tester.getRect(drag);
    expect(bottomRight.top, greaterThan(topRight.top + 10));
    expect(bottomRight.right, topRight.right);
    expect(bottomRight.bottom, lessThan(320));
    await tester.drag(drag, const Offset(0, -92));
    await tester.pump();
    expect(tester.getRect(drag), topRight);
  });

  testWidgets('reduced motion applies chrome changes immediately', (
    tester,
  ) async {
    _view(tester, const Size(390, 720));
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_call(reduceMotion: true));
    final chrome = find.byKey(const ValueKey('call-control-chrome'));
    final fade = find.descendant(
      of: chrome,
      matching: find.byType(FadeTransition),
    );
    final preview = tester.getRect(find.byKey(_local));
    await tester.tapAt(const Offset(194, 360));
    await tester.pump();
    expect(tester.widget<FadeTransition>(fade.first).opacity.value, 0);
    expect(tester.getRect(find.byKey(_local)).top, 10);
    await tester.tapAt(const Offset(194, 360));
    await tester.pump();
    expect(tester.widget<FadeTransition>(fade.first).opacity.value, 1);
    expect(tester.getRect(find.byKey(_local)), preview);
  });

  testWidgets('minimized video is draggable, clamped, and tap restores it', (
    tester,
  ) async {
    _view(tester, const Size(390, 720));
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var restored = 0;
    var underlying = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Stack(
          fit: StackFit.expand,
          children: [
            Align(
              alignment: Alignment.center,
              child: TextButton(
                onPressed: () => underlying++,
                child: const Text('Background control'),
              ),
            ),
            PairzeeMinimizedCall(
              partnerName: 'QA Two',
              status: '0:30',
              video: true,
              preview: const ColoredBox(color: Colors.blue),
              onRestore: () => restored++,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final drag = find.byKey(const ValueKey('minimized-call-drag'));
    final first = tester.getRect(drag);
    expect(first.height, greaterThan(first.width));
    final gesture = await tester.startGesture(first.center);
    await gesture.moveBy(const Offset(-40, 40));
    await tester.pump();
    await gesture.moveBy(const Offset(-300, 600));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    final moved = tester.getRect(drag);
    expect(moved.left, lessThan(first.left));
    expect(moved.top, greaterThan(first.top));
    expect(moved.left, greaterThanOrEqualTo(12));
    expect(moved.bottom, lessThanOrEqualTo(708));
    expect(restored, 0);

    _view(tester, const Size(640, 320));
    await tester.pumpAndSettle();
    final rotated = tester.getRect(drag);
    expect(rotated.height, greaterThan(rotated.width));
    expect(rotated.right, lessThanOrEqualTo(628));
    expect(rotated.bottom, lessThanOrEqualTo(308));
    await tester.tap(find.text('Background control'));
    expect(underlying, 1);
    await tester.tap(find.byTooltip('Return to video call'));
    expect(restored, 1);
    expect(tester.takeException(), isNull);
  });

  for (final video in [false, true]) {
    testWidgets(
        'bottom drop hides a ${video ? 'video' : 'voice'} tile without ending',
        (tester) async {
      _view(tester, const Size(390, 720));
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var restored = 0;
      await tester.pumpWidget(MaterialApp(
        home: PairzeeMinimizedCall(
          partnerName: 'Nila',
          status: '0:30',
          video: video,
          preview: video ? const ColoredBox(color: Colors.blue) : null,
          onRestore: () => restored++,
        ),
      ));
      await tester.pumpAndSettle();
      final drag = find.byKey(const ValueKey('minimized-call-drag'));
      final gesture = await tester.startGesture(tester.getCenter(drag));
      await gesture.moveBy(const Offset(-50, 40));
      await tester.pump();
      expect(find.text('Drag here to hide'), findsOneWidget);
      final x = tester.getCenter(drag).dx;
      await gesture.moveBy(Offset(195 - x, 450));
      await tester.pump();
      expect(find.text('Release to hide'), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(drag, findsNothing);
      expect(restored, 0);
      await tester.tap(find.byKey(const ValueKey('restore-dismissed-call')));
      expect(restored, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'minimized voice call uses a portrait tile without a video feed',
    (tester) async {
      _view(tester, const Size(390, 720));
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: PairzeeMinimizedCall(
            partnerName: 'Nila',
            status: 'Reconnecting…',
            video: false,
            onRestore: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      final drag = find.byKey(const ValueKey('minimized-call-drag'));
      final tile = tester.getSize(drag);
      expect(tile.height, greaterThan(tile.width));
      expect(find.text('Nila'), findsOneWidget);
      expect(find.text('Reconnecting…'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a live call without decoded video shows a useful placeholder', (
    tester,
  ) async {
    Widget call(bool partnerCameraOn) => MaterialApp(
          home: PairzeeCallScreen(
            phase: PairzeeCallPhase.active,
            partnerName: 'QA Two',
            video: true,
            elapsed: '0:30',
            partnerCameraOn: partnerCameraOn,
            localVideo: const ColoredBox(key: _local, color: Colors.red),
            onEnd: () {},
          ),
        );
    await tester.pumpWidget(call(true));
    expect(find.text('Waiting for video…'), findsOneWidget);
    expect(find.byKey(_local), findsOneWidget);
    expect(find.byTooltip('End call'), findsOneWidget);
    await tester.pumpWidget(call(false));
    expect(find.text('Their camera is off'), findsOneWidget);
    expect(find.text('Waiting for video…'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
