import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/pair/chat_sheet.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

class _ChatApp extends AppState {
  final messages = StreamController<ChatMessageDto>.broadcast();
  @override
  Stream<ChatMessageDto> get onChatMessage => messages.stream;
}

ChatMessageDto _line(int i) => ChatMessageDto(
  id: '${1000 + i}',
  pairId: 'fixture-pair',
  senderId: 'partner',
  kind: 'text',
  text: 'Chat message number $i',
  createdAt: DateTime.now().subtract(Duration(minutes: 100 - i)).toIso8601String(),
);

void main() {
  testWidgets('opens at newest in a long chat and does not jump during history reading',
      (tester) async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in ['xyz.luan/audioplayers.global', 'xyz.luan/audioplayers.global/events']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers'), (call) async {
        if (call.method == 'create') {
          final id = (call.arguments as Map)['playerId'];
          messenger.setMockMethodCallHandler(
            MethodChannel('xyz.luan/audioplayers/events/$id'), (_) async => null,
          );
        }
        return null;
      },
    );
    tester.view.physicalSize = const Size(360, 660);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = _ChatApp()
      ..user = UserMe.fromJson({
        'id': 'reader', 'name': 'Reader', 'pairId': 'fixture-pair', 'onboarded': true,
      });
    final firstLoad = Completer<({List<ChatMessageDto> items, String? nextCursor, bool deliveryPreview})>();
    await tester.pumpWidget(MaterialApp(
      theme: buildPairzeeTheme(Brightness.light),
      home: Scaffold(body: ChatSheet(appState: app, loadMessages: ({before}) => firstLoad.future)),
    ));
    firstLoad.complete((
      items: List.generate(70, (index) => _line(70 - index)),
      nextCursor: null,
      deliveryPreview: false,
    ));
    await tester.pumpAndSettle();

    final list = find.byType(ListView);
    final controller = tester.widget<ListView>(list).controller!;
    expect(find.text('Chat message number 70').hitTestable(), findsOneWidget);
    expect(find.text('Chat message number 1').hitTestable(), findsNothing);
    expect(controller.position.extentBefore, closeTo(0, 1));

    await tester.drag(list, const Offset(0, 390));
    await tester.pumpAndSettle();
    expect(controller.position.extentBefore, greaterThan(150));
    app.messages.add(_line(71));
    await tester.pumpAndSettle();
    expect(controller.position.extentBefore, greaterThan(150));
    expect(find.text('Chat message number 71').hitTestable(), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await app.messages.close();
    app.dispose();
  });
}
