import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/calls/call_picture_in_picture.dart';

void main() {
  testWidgets('the portrait float shows only one remote video preview',
      (tester) async {
    tester.view.physicalSize = const Size(96, 128);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(
      home: CallPictureInPicture(
        video: true,
        reconnecting: true,
        preview: ColoredBox(key: ValueKey('remote'), color: Colors.green),
      ),
    ));
    final preview = find.byKey(const ValueKey('remote'));
    expect(preview, findsOneWidget);
    expect(tester.getSize(preview), const Size(96, 128));
    expect(find.text('Reconnecting…'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('voice float never paints a video preview', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: CallPictureInPicture(
        video: false,
        reconnecting: false,
        preview: ColoredBox(key: ValueKey('remote'), color: Colors.green),
      ),
    ));
    expect(find.byKey(const ValueKey('remote')), findsNothing);
    expect(find.text('Voice call'), findsOneWidget);
  });
}
