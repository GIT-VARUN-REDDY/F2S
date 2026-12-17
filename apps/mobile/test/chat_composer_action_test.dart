import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/pair/chat_sheet.dart';
import 'package:pairzee/features/pair/chat_voice_recorder.dart';

void main() {
  testWidgets('mic and send never appear together, and recording takes priority',
      (tester) async {
    final draft = TextEditingController();
    var sent = 0;
    var voice = 0;
    const mic = 'Record voice note';
    const send = 'Send message';
    const stop = 'Stop and send voice note';
    const retry = 'Retry voice note';

    Future<void> build(ChatVoicePhase phase,
        {bool enabled = true, bool error = false}) =>
        tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: ChatComposerAction(
              draft: draft,
              phase: phase,
              voiceError: error,
              canCompose: enabled,
              onTextSend: () => sent++,
              onVoiceToggle: () => voice++,
            ),
          ),
        ));

    await build(ChatVoicePhase.idle);
    expect(find.byTooltip(mic), findsOneWidget);
    expect(find.byTooltip(send), findsNothing);

    draft.text = '  ';
    await tester.pump();
    expect(find.byTooltip(mic), findsOneWidget);

    draft.text = 'Hello';
    await tester.pump();
    expect(find.byTooltip(mic), findsNothing);
    await tester.tap(find.byTooltip(send));
    expect(sent, 1);

    await build(ChatVoicePhase.idle, enabled: false);
    await tester.tap(find.byTooltip(send));
    expect(sent, 1);

    await build(ChatVoicePhase.recording, enabled: false);
    expect(find.byTooltip(send), findsNothing);
    expect(find.byTooltip(mic), findsNothing);
    await tester.tap(find.byTooltip(stop));
    expect(voice, 1);
    expect(draft.text, 'Hello');

    await build(ChatVoicePhase.ready, enabled: false, error: true);
    expect(find.byTooltip(send), findsNothing);
    await tester.tap(find.byTooltip(retry));
    expect(voice, 2);

    await tester.pumpWidget(const SizedBox.shrink());
    draft.dispose();
  });
}
