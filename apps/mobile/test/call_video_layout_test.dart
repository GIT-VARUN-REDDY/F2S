import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/calls/call_screen.dart';

const _local = ValueKey('test-local-texture');
const _remote = ValueKey('test-remote-texture');

Widget _call({bool cameraOn = true, bool reduceMotion = false}) => MaterialApp(
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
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
    onEnd: () {},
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

  testWidgets('minimized video is draggable, clamped, and tap restores it', (
    tester,
  ) async {
    _view(tester, const Size(390, 720));
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var restored = 0;
    var underlying = 0;
    await tester.pumpWidget(MaterialApp(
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
    ));
    await tester.pumpAndSettle();
    final drag = find.byKey(const ValueKey('minimized-call-drag'));
    final first = tester.getRect(drag);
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
    expect(rotated.right, lessThanOrEqualTo(628));
    expect(rotated.bottom, lessThanOrEqualTo(308));
    await tester.tap(find.text('Background control'));
    expect(underlying, 1);
    await tester.tap(find.byTooltip('Return to video call'));
    expect(restored, 1);
    expect(tester.takeException(), isNull);
  });
}
