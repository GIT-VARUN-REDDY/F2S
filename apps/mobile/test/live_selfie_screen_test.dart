import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/profile/live_selfie_screen.dart';

void main() {
  testWidgets(
      'camera gate explains the private comparison before opening camera',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: LiveSelfieScreen(loadStatus: (_, {String? id}) async =>
        (state: 'none', id: null, deadline: null, message: null, user: null)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Agree and open camera'), findsOneWidget);
    expect(
        find.textContaining('only to your main profile photo'), findsOneWidget);
    expect(
        find.textContaining('doesn’t verify your name or age'), findsOneWidget);
    expect(find.text('Take first shot'), findsNothing);
  });

  test('preview result survives cached session and pair updates', () {
    final user = UserMe.fromJson(
        {'id': 'p1', 'photoVerified': true, 'liveSelfieEnabled': true});
    final changed = user.withPairId('pair1').withMood('happy');
    expect(UserMe.fromJson(changed.toCacheJson()).photoVerified, isTrue);
    expect(UserMe.fromJson(changed.toCacheJson()).liveSelfieEnabled, isTrue);
    expect(changed.withPhotoVerdict(false).pairId, 'pair1');
    expect(
        ProfileDto.fromJson({'id': 'p1', 'photoVerified': true})
            .copyWith(reaction: 'heart')
            .photoVerified,
        isTrue);
  });

  test('camera capture is resized, stripped of EXIF and remains a JPEG', () {
    final source = img.Image(width: 1200, height: 800);
    source.exif.imageIfd['Artist'] = 'fixture';
    final encoded = Uint8List.fromList(img.encodeJpg(source));
    expect(img.decodeJpg(encoded)!.exif.imageIfd['Artist'], isNotNull);
    final clean = img.decodeJpg(makeSelfieJpeg(encoded))!;
    expect(clean.width, 640);
    expect(clean.height, 427);
    expect(clean.exif.imageIfd['Artist'], isNull);
  });
}
