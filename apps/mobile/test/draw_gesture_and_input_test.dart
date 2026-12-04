import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/pair/whiteboard_tab.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

class _DrawState extends AppState {
  _DrawState() {
    user = UserMe.fromJson({'id': 'me', 'pairId': 'pair'});
  }

  final strokes = <Map<String, dynamic>>[];

  @override
  bool get drawConnected => true;

  @override
  Future<List<Map<String, dynamic>>> syncDrawBoard() async => [];

  @override
  bool sendDrawEvent(String event, [Map<String, dynamic>? payload]) {
    if (event == 'board:stroke' && payload != null) strokes.add(payload);
    return true;
  }
}

void main() {
  testWidgets('vertical strokes draw without scrolling the page',
      (tester) async {
    tester.view.physicalSize = const Size(1100, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = _DrawState();
    final scroll = ScrollController();
    addTearDown(app.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: buildPairzeeTheme(Brightness.light),
      home: Scaffold(
        body: SingleChildScrollView(
          controller: scroll,
          child: Column(
            children: [
              const SizedBox(height: 90, width: double.infinity),
              SizedBox(width: 620, child: WhiteboardTab(appState: app)),
              const SizedBox(height: 400),
            ],
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final canvas = find.byKey(const Key('pairzee-draw-canvas'));
    final bounds = tester.getRect(canvas);
    final start = bounds.topLeft + const Offset(40, 45);
    final drag = await tester.startGesture(start);
    await drag.moveBy(const Offset(0, -60));
    await drag.moveBy(const Offset(0, 100));
    await drag.up();
    await tester.pumpAndSettle();

    expect(scroll.offset, 0);
    expect(app.strokes, hasLength(3));
    expect((app.strokes.first['points'] as List).first, [
      closeTo(40 / bounds.width, 0.001),
      closeTo(45 / bounds.height, 0.001)
    ]);
    expect((app.strokes.first['points'] as List)[1][1], 0);
    expect(app.strokes.map((stroke) => stroke['id']).toSet(), hasLength(1));
    expect(app.strokes.last['done'], true);

    await tester.tapAt(start);
    expect(app.strokes.last['done'], true);
    expect(app.strokes.last['points'], hasLength(1));

    // Fill mode also locks page scrolling over the board, but fills only on tap.
    final fill = find.ancestor(
      of: find.text('Fill loop'),
      matching: find.byType(ChoiceChip),
    );
    tester.widget<ChoiceChip>(fill).onSelected!(true);
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(fill).selected, isTrue);
    final beforeScroll = scroll.offset;
    final beforeStrokes = app.strokes.length;
    await tester.dragFrom(start, const Offset(0, -85));
    await tester.pumpAndSettle();
    expect(scroll.offset, beforeScroll);
    expect(app.strokes, hasLength(beforeStrokes));
    await tester.tap(canvas);
    expect(app.strokes.last['kind'], 'fill');

    final outside = Offset(bounds.right + 24, bounds.center.dy);
    await tester.dragFrom(outside, const Offset(0, -85));
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(beforeScroll));
  });

  for (final brightness in Brightness.values) {
    testWidgets(
        'inputs inherit resting, focused and error outlines in ${brightness.name}',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: buildPairzeeTheme(brightness),
        home: Scaffold(
          body: Column(
            children: [
              const TextField(decoration: InputDecoration(labelText: 'Email')),
              const TextField(
                  obscureText: true,
                  decoration: InputDecoration(labelText: 'Password')),
              const TextField(
                  decoration: InputDecoration(
                      labelText: 'YouTube link', errorText: 'Invalid link')),
              const TextField(
                  decoration: InputDecoration(hintText: 'Message...')),
            ],
          ),
        ),
      ));
      final decorators =
          tester.widgetList<InputDecorator>(find.byType(InputDecorator));
      expect(decorators, hasLength(4));
      for (final decorator in decorators) {
        final decoration = decorator.decoration;
        expect(decoration.enabledBorder, isA<OutlineInputBorder>());
        expect(decoration.enabledBorder!.borderSide.style, BorderStyle.solid);
        expect(decoration.focusedBorder!.borderSide.width,
            greaterThan(decoration.enabledBorder!.borderSide.width));
        expect(decoration.errorBorder!.borderSide.color,
            isNot(decoration.enabledBorder!.borderSide.color));
      }
      await tester.tap(find.byType(TextField).first);
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<InputDecorator>(find.byType(InputDecorator).first)
              .isFocused,
          isTrue);
    });
  }
}
