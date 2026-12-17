import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/app_state.dart';
import 'package:pairzee/core/growth.dart';
import 'package:pairzee/core/models.dart';
import 'package:pairzee/features/discover/discover_screen.dart';
import 'package:pairzee/theme/pairzee_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _fullUrl = 'https://fixture.invalid/landscape.png';
const _secondUrl = 'https://fixture.invalid/second.png';

class _ImageClient extends Fake implements HttpClient {
  _ImageClient(this.bytes);
  final Uint8List bytes;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _ImageRequest(bytes);
}

class _ImageRequest extends Fake implements HttpClientRequest {
  _ImageRequest(this.bytes);
  final Uint8List bytes;
  @override
  Future<HttpClientResponse> close() async => _ImageResponse(bytes);
}

class _ImageResponse extends Stream<List<int>> implements HttpClientResponse {
  _ImageResponse(this.bytes);
  final Uint8List bytes;
  @override
  int get statusCode => HttpStatus.ok;
  @override
  int get contentLength => bytes.length;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      Stream<List<int>>.value(bytes).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<Uint8List> _landscapeFixture() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(const Rect.fromLTWH(0, 0, 480, 220),
      Paint()..color = const Color(0xFFFFE1B0));
  // Make it easy to identify the portion cropped by the cover fit.
  canvas.drawRect(const Rect.fromLTWH(0, 0, 60, 220),
      Paint()..color = const Color(0xFFF26559));
  canvas.drawRect(const Rect.fromLTWH(420, 0, 60, 220),
      Paint()..color = const Color(0xFF57CAB7));
  final picture = recorder.endRecording();
  final image = await picture.toImage(480, 220);
  final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
  image.dispose();
  picture.dispose();
  return data.buffer.asUint8List();
}

void main() {
  bool loadedFont = false;
  setUpAll(() async {
    final artifacts = File(Platform.resolvedExecutable).parent.parent.parent;
    final fonts = '${artifacts.path}/material_fonts';
    if (!File('$fonts/Roboto-Regular.ttf').existsSync()) return;
    final roboto = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium', 'Bold', 'Black']) {
      roboto.addFont(File('$fonts/Roboto-$weight.ttf')
          .readAsBytes()
          .then(ByteData.sublistView));
    }
    await roboto.load();
    await (FontLoader('MaterialIcons')
          ..addFont(File('$fonts/MaterialIcons-Regular.otf')
              .readAsBytes()
              .then(ByteData.sublistView)))
        .load();
    loadedFont = true;
  });
  for (final brightness in Brightness.values) {
    testWidgets(
        'Discover photo fills the card behind independent pills in ${brightness.name}',
        (tester) async {
      tester.view.physicalSize = Size(loadedFont ? 320 : 390, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final bytes = (await tester.runAsync(_landscapeFixture))!;
      debugNetworkImageHttpClientProvider = () => _ImageClient(bytes);
      try {
        SharedPreferences.setMockInitialValues(
            {'pairzee.discover_tutorial.viewer-pills': true});
        final state = AppState()
          ..booted = true
          ..user = UserMe.fromJson({
            'id': 'viewer-pills',
            'name': 'Ari',
            'onboarded': true,
            'city': 'Bengaluru',
          });
        final surface = GlobalKey();
        await tester.pumpWidget(RepaintBoundary(
          key: surface,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildPairzeeTheme(brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.4),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: Scaffold(
              body: DiscoverScreen(
                appState: state,
                loadRequests: () async => [],
                loadGrowth: () async => const GrowthStatus(enabled: false),
                loadPage: ({
                  minAge = 18,
                  maxAge = 80,
                  maxKm,
                  verifiedOnly = false,
                  onlineOnly = false,
                  genders = const <String>[],
                  interests = const <String>[],
                  cursor,
                }) async =>
                    (
                  items: const [
                    ProfileDto(
                      id: 'renu',
                      name: 'Renu',
                      age: 26,
                      city: 'Hyderabad',
                      distanceKm: 2,
                      compat: 21,
                      gender: 'woman',
                      interests: ['music', 'art'],
                      verified: true,
                      photos: [
                        PhotoDto(
                            publicId: 'first', url: _fullUrl, thumb: _fullUrl),
                        PhotoDto(
                            publicId: 'second',
                            url: _secondUrl,
                            thumb: _secondUrl),
                      ],
                    ),
                  ],
                  nextCursor: null,
                ),
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        final photo = find.byWidgetPredicate((widget) =>
            widget is Image &&
            widget.image is ResizeImage &&
            (widget.image as ResizeImage).imageProvider is NetworkImage);
        expect(photo, findsOneWidget);
        NetworkImage currentProvider() =>
            (tester.widget<Image>(photo).image as ResizeImage).imageProvider
                as NetworkImage;
        expect(currentProvider().url, _fullUrl);
        expect(tester.widget<Image>(photo).fit, BoxFit.cover);
        final photoRect = tester.getRect(photo);
        final info = find.byKey(const ValueKey('discover-photo-info'));
        for (final label in [
          'Renu, 26',
          'Hyderabad · 2 km away',
        ]) {
          final labelFinder =
              find.descendant(of: info, matching: find.text(label));
          expect(labelFinder, findsOneWidget);
          expect(photoRect.contains(tester.getCenter(labelFinder)), isTrue);
        }
        final details = find.textContaining('Match 21/100');
        expect(details, findsOneWidget);
        expect(tester.widget<Text>(details).data, contains('Woman'));
        expect(tester.getTopLeft(details).dy, greaterThan(photoRect.bottom));
        expect(find.text('Discover'), findsOneWidget);
        expect(find.text('Request to pair'), findsOneWidget);
        final pills = tester.widgetList<DecoratedBox>(
          find.descendant(of: info, matching: find.byType(DecoratedBox)),
        );
        expect(pills.length, 2);
        for (final pill in pills) {
          final decoration = pill.decoration as BoxDecoration;
          expect(decoration.border, isNull);
          for (final color in decoration.gradient!.colors) {
            expect(color.a, lessThan(0.83));
            final onWhite = Color.alphaBlend(color, Colors.white);
            expect(
                1.05 / (0.05 + onWhite.computeLuminance()), greaterThan(4.5));
          }
        }
        await tester.runAsync(() async {
          final context = photo.evaluate().single;
          await precacheImage(tester.widget<Image>(photo).image, context);
        });
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final boundary = surface.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
          final picture = await boundary.toImage();
          try {
            final pixels = (await picture.toByteData())!;
            int paintChannel(Offset at, int channel) => pixels.getUint8(
                (at.dy.round() * picture.width + at.dx.round()) * 4 + channel);
            final sample = [
              photoRect.topLeft + const Offset(25, 65),
              photoRect.topRight + const Offset(-25, 65),
              photoRect.center,
            ];
            // The wide fixture is cropped to its tan center. The upper
            // sides must be photo pixels, not the old letterbox.
            for (final point in sample) {
              expect(paintChannel(point, 0), greaterThan(220));
              expect(paintChannel(point, 1), greaterThan(195));
              expect(paintChannel(point, 2), inInclusiveRange(156, 192));
            }
            final path = Platform.environment['PAIRZEE_DISCOVER_PILLS_SHOTS'];
            if (path != null) {
              final data =
                  await picture.toByteData(format: ui.ImageByteFormat.png);
              await Directory(path).create(recursive: true);
              await File('$path/discover-photo-${brightness.name}.png')
                  .writeAsBytes(data!.buffer.asUint8List());
            }
          } finally {
            picture.dispose();
          }
        });
        await tester.tapAt(Offset(photoRect.right - 24, photoRect.center.dy));
        await tester.pumpAndSettle();
        expect(currentProvider().url, _secondUrl);
        expect(find.byTooltip('Report or block'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        state.dispose();
      } finally {
        debugNetworkImageHttpClientProvider = null;
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
      }
    });
  }
}
