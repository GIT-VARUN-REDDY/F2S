import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/app_state.dart';
import '../../core/temporary_media.dart';
import '../../theme/pairzee_theme.dart';
import 'pair_surface.dart';

class _Stroke {
  _Stroke({
    required this.id,
    required this.colorHex,
    required this.size,
    required this.brush,
    required this.kind,
    required this.points,
    required this.by,
  });

  final String id;
  final String colorHex;
  final double size;
  final String brush; // 'pen' | 'marker' | 'neon' | 'eraser'
  final String kind; // 'stroke' | 'fill'
  final List<Offset> points;
  final String by;
}

Color _fromHex(String hex) {
  final h = hex.replaceFirst('#', '');
  return Color(int.parse('FF$h', radix: 16));
}

class WhiteboardTab extends StatefulWidget {
  const WhiteboardTab({super.key, required this.appState});
  final AppState appState;

  @override
  State<WhiteboardTab> createState() => _WhiteboardTabState();
}

class _WhiteboardTabState extends State<WhiteboardTab> {
  final GlobalKey _boardKey = GlobalKey();
  bool _exporting = false;
  final List<_Stroke> _strokes = [];
  static const _defaultInk = '#6846a6';
  String _colorHex = _defaultInk;
  double _size = 5;
  String _brush = 'pen';
  String _mode = 'stroke'; // 'stroke' | 'fill'
  _Stroke? _active;
  int? _drawingPointer;
  Offset? _fillStart;
  StreamSubscription? _sub1;
  StreamSubscription? _sub2;
  StreamSubscription? _sub3;
  late final AppLifecycleListener _lifecycle;
  int _syncGeneration = 0;
  bool _online = false;
  bool _ready = false;
  String? _syncError;
  (String?, String?)? _scope;

  (String?, String?) get _currentScope => (widget.appState.user?.id, widget.appState.user?.pairId);
  bool get _canDraw => _ready && widget.appState.drawConnected &&
      _scope == _currentScope && _currentScope.$2 != null;


  static const _palette = [
    ('Porcelain', '#f6f5ff'),
    ('Mint', '#46e3d2'),
    ('Lavender', '#9a86ff'),
    ('Lilac', '#caadf6'),
    ('Violet', _defaultInk),
    ('Honey', '#ffc866'),
    ('Leaf', '#5fe3a1'),
    ('Ink', '#15133a'),
  ];

  @override
  void initState() {
    super.initState();
    _sub1 = widget.appState.onBoardStroke.listen((chunk) {
      if (!mounted || !_canDraw) return;
      setState(() => _applyChunk(chunk));
    });
    _sub2 = widget.appState.onBoardUndo.listen((raw) {
      if (!mounted || !_canDraw) return;
      final id = raw['id'] as String?;
      if (id != null) setState(() => _strokes.removeWhere((s) => s.id == id));
    });
    _sub3 = widget.appState.onBoardClear.listen((_) {
      if (mounted && _canDraw) {
        setState(() {
          _strokes.clear();
          _active = null;
          _drawingPointer = null;
          _fillStart = null;
        });
      }
    });
    _lifecycle = AppLifecycleListener(onResume: () {
      if (_online) unawaited(_sync());
    });
    widget.appState.addListener(_connectionChanged);
    _connectionChanged();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    widget.appState.removeListener(_connectionChanged);
    _syncGeneration++;
    _sub1?.cancel();
    _sub2?.cancel();
    _sub3?.cancel();
    super.dispose();
  }

  void _connectionChanged() {
    final scope = _currentScope;
    final online = widget.appState.drawConnected && scope.$2 != null;
    if (!mounted || (online == _online && scope == _scope)) return;
    _syncGeneration++;
    setState(() {
      if (_scope != scope) _strokes.clear();
      _scope = scope;
      _online = online;
      _ready = false;
      _syncError = null;
      _active = null;
      _drawingPointer = null;
      _fillStart = null;
    });
    if (online) unawaited(_sync());
  }

  Future<void> _sync() async {
    if (!mounted || !_online || _scope != _currentScope) return;
    final revision = ++_syncGeneration;
    setState(() {
      _ready = false;
      _syncError = null;
      _active = null;
      _drawingPointer = null;
      _fillStart = null;
    });
    try {
      final snapshot = await widget.appState.syncDrawBoard();
      if (!mounted || revision != _syncGeneration || !_online || _scope != _currentScope) return;
      setState(() {
        _strokes.clear();
        for (final item in snapshot) {
          _applyChunk(item);
        }
        _ready = true;
      });
    } catch (_) {
      if (!mounted || revision != _syncGeneration) return;
      setState(() => _syncError = 'Could not restore Draw.');
    }
  }

  void _applyChunk(Map<String, dynamic> c) {
    final id = (c['id'] as String?) ?? '';
    final pts = ((c['points'] as List?) ?? [])
        .map((p) => Offset(((p as List)[0] as num).toDouble(), (p[1] as num).toDouble()))
        .toList();
    final existing = _strokes.where((s) => s.id == id).firstOrNull;
    if (existing != null) {
      // The final protocol packet repeats the previous endpoint.
      existing.points.addAll(pts.skip(
        pts.isNotEmpty && existing.points.lastOrNull == pts.first ? 1 : 0,
      ));
    } else {
      _strokes.add(
        _Stroke(
          id: id,
          colorHex: (c['color'] as String?) ?? '#46e3d2',
          size: ((c['size'] as num?) ?? 4).toDouble(),
          brush: (c['brush'] as String?) ?? 'pen',
          kind: (c['kind'] as String?) ?? 'stroke',
          points: pts,
          by: (c['by'] as String?) ?? '',
        ),
      );
    }
  }

  void _emitStroke(_Stroke s, List<Offset> pts, {bool done = false}) {
    if (!_canDraw) return;
    widget.appState.sendDrawEvent('board:stroke', {
      'id': s.id,
      'color': s.colorHex,
      'size': s.size,
      'brush': s.brush,
      'kind': s.kind,
      'points': pts.map((o) => [o.dx.clamp(0.0, 1.0), o.dy.clamp(0.0, 1.0)]).toList(),
      'done': done,
    });
  }

  void _finishStroke(int pointer, {Offset? position}) {
    if (_drawingPointer != pointer) return;
    final s = _active;
    final fillStart = _fillStart;
    _drawingPointer = null;
    _active = null;
    _fillStart = null;
    if (!_canDraw) return;
    if (s != null) {
      _emitStroke(s, [s.points.last], done: true);
    } else if (fillStart != null && position != null && _mode == 'fill') {
      final fill = _newStroke(position, kind: 'fill', brush: 'pen');
      setState(() => _strokes.add(fill));
      _emitStroke(fill, [position], done: true);
    }
  }

  _Stroke _newStroke(Offset point, {required String kind, required String brush}) =>
      _Stroke(
        id: '${DateTime.now().microsecondsSinceEpoch}',
        colorHex: _colorHex,
        size: _size,
        brush: brush,
        kind: kind,
        points: [point],
        by: widget.appState.user!.id,
      );

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return LiquidGlassCard(
      strong: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PairActivityHeading(
            icon: Icons.brush_outlined,
            title: 'Draw Together',
            scene: PairGlassScene.studio,
            subtitle: 'A canvas you both can draw on.',
          ),
          const SizedBox(height: 12),
          if (!_online || _syncError != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    !_online ? 'Draw is offline. Editing is paused.' : _syncError!,
                  ),
                ),
                if (_online && _syncError != null)
                  TextButton(onPressed: _sync, child: const Text('Retry')),
              ],
            ),
          // Colors section
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
            children: [
              ..._palette.map((swatch) {
                final (name, hex) = swatch;
                final on = _colorHex == hex && _brush != 'eraser';
                return Semantics(
                  button: true,
                  selected: on,
                  label: '$name color',
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() {
                      _colorHex = hex;
                      if (_brush == 'eraser') _brush = 'pen';
                    }),
                    child: SizedBox.square(
                      dimension: 44,
                      child: Center(
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _fromHex(hex),
                            border: Border.all(color: on ? c.ink : c.edgeStrong, width: on ? 2 : 1),
                          ),
                          child: on ? Center(
                            child: Icon(Icons.check, size: 16,
                              color: _fromHex(hex).computeLuminance() > 0.46 ? Colors.black : Colors.white),
                          ) : null,
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ],
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 2,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              IconButton(
                icon: const Icon(Icons.undo_rounded),
                tooltip: 'Undo',
                onPressed: _canDraw ? () => widget.appState.sendDrawEvent('board:undo') : null,
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline_rounded),
                tooltip: 'Clear canvas',
                onPressed: _canDraw ? () => widget.appState.sendDrawEvent('board:clear') : null,
              ),
              IconButton(
                icon: const Icon(Icons.ios_share_rounded),
                tooltip: 'Save PNG',
                onPressed: _exporting ? null : () async {
                  setState(() => _exporting = true);
                  ui.Image? image;
                  try {
                    final boundary = _boardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
                    if (boundary == null) return;
                    image = await boundary.toImage(pixelRatio: 2.0);
                    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
                    image.dispose();
                    image = null;
                    if (bytes == null || !mounted) return;
                    final file = await TemporaryMedia.shared.create(TemporaryMediaKind.drawing);
                    await file.writeAsBytes(bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes));
                    if (!mounted) return;
                    final name = 'pairzee-drawing-${DateTime.now().millisecondsSinceEpoch}.png';
                    await Share.shareXFiles(
                      [XFile(file.path)],
                      text: 'Drawn together on Pairzee',
                      fileNameOverrides: [name],
                    );
                    // share_plus copies to its FileProvider cache on Android.
                    // Our source bitmap file is no longer needed after that handoff.
                    if (Platform.isAndroid) {
                      unawaited(TemporaryMedia.shared.discard(file, TemporaryMediaKind.drawing));
                    }
                  } catch (_) {
                    if (mounted) {
                      ScaffoldMessenger.of(this.context).showSnackBar(
                        const SnackBar(content: Text('Couldn’t export the drawing. Try again.')),
                      );
                    }
                  } finally {
                    image?.dispose();
                    if (mounted) setState(() => _exporting = false);
                  }
                },
              ),
              PopupMenuButton<String>(
                tooltip: _mode == 'fill' ? 'Tool: Fill loop' :
                    'Tool: ${_brush[0].toUpperCase()}${_brush.substring(1)}',
                initialValue: _mode == 'fill' ? 'fill' : _brush,
                icon: Icon(switch (_mode == 'fill' ? 'fill' : _brush) {
                  'fill' => Icons.format_color_fill_rounded,
                  'marker' => Icons.edit_rounded,
                  'neon' => Icons.auto_awesome_rounded,
                  'eraser' => Icons.backspace_outlined,
                  _ => Icons.brush_outlined,
                }),
                onSelected: (tool) => setState(() {
                  _mode = tool == 'fill' ? 'fill' : 'stroke';
                  if (tool != 'fill') _brush = tool;
                }),
                itemBuilder: (_) => [
                  for (final tool in const ['pen', 'marker', 'neon', 'eraser', 'fill'])
                    PopupMenuItem(
                      value: tool,
                      child: Text(tool == 'fill' ? 'Fill loop' :
                          '${tool[0].toUpperCase()}${tool.substring(1)}'),
                    ),
                ],
              ),
                PopupMenuButton<double>(
                  tooltip: 'Stroke width',
                  initialValue: _size,
                  icon: const Icon(Icons.line_weight_rounded, size: 21),
                  onSelected: (size) => setState(() => _size = size),
                  itemBuilder: (_) => [
                    for (final size in [3.0, 6.0, 12.0])
                      PopupMenuItem(
                        value: size,
                        child: Row(children: [
                          Icon(Icons.circle, size: size + 3, color: c.ink2),
                          const SizedBox(width: 12),
                          Text('${size.round()} points'),
                        ]),
                      ),
                  ],
                ),
              ],
          ),

          const SizedBox(height: 10),
          AspectRatio(
            aspectRatio: 4 / 4.4,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Container(
                decoration: BoxDecoration(
                  color: c.isDark ? c.glassSolid : Colors.white,
                  border: Border.all(color: c.edge),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: LayoutBuilder(
                  builder: (_, box) {
                    Offset toNorm(Offset p) => Offset(
                      (p.dx / box.maxWidth).clamp(0.0, 1.0),
                      (p.dy / box.maxHeight).clamp(0.0, 1.0),
                    );
                      return RawGestureDetector(
                        key: const Key('pairzee-draw-canvas'),
                        behavior: HitTestBehavior.opaque,
                        // Claim a stroke before the enclosing vertical ScrollView
                        // can interpret that same finger movement as a scroll.
                        gestures: {
                          if (_canDraw)
                            EagerGestureRecognizer:
                                GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                              () => EagerGestureRecognizer(
                                allowedButtonsFilter: (buttons) => buttons == kPrimaryButton,
                              ),
                              (_) {},
                            ),
                        },
                        child: Listener(
                          onPointerDown: (e) {
                            if (!_canDraw || e.buttons != kPrimaryButton ||
                                _drawingPointer != null) {
                              return;
                            }
                            _drawingPointer = e.pointer;
                            _fillStart = _mode == 'fill' ? e.position : null;
                            if (_fillStart != null) return;
                            final s = _newStroke(
                              toNorm(e.localPosition), kind: 'stroke', brush: _brush,
                            );
                            setState(() {
                              _active = s;
                              _strokes.add(s);
                            });
                          },
                          onPointerMove: (e) {
                            if (!_canDraw || _drawingPointer != e.pointer) return;
                            final start = _fillStart;
                            if (start != null &&
                                (e.position - start).distance > kTouchSlop) {
                              _fillStart = null;
                            }
                            final s = _active;
                            if (s == null) return;
                            final pt = toNorm(e.localPosition);
                            if (pt == s.points.last) return;
                            // Include the down point in the first network chunk.
                            final chunk = s.points.length == 1
                                ? [s.points.first, pt]
                                : [pt];
                            setState(() => s.points.add(pt));
                            _emitStroke(s, chunk);
                          },
                          onPointerUp: (e) {
                            final start = _fillStart;
                            final isTap = start != null &&
                                (e.position - start).distance <= kTouchSlop;
                            _finishStroke(
                              e.pointer,
                              position: isTap ? toNorm(e.localPosition) : null,
                            );
                          },
                          onPointerCancel: (e) => _finishStroke(e.pointer),
                          child: RepaintBoundary(
                            key: _boardKey,
                            child: CustomPaint(
                              painter: _BoardPainter(strokes: List.of(_strokes), bg: c.isDark ? c.glassSolid : Colors.white),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                      );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BoardPainter extends CustomPainter {
  _BoardPainter({required this.strokes, required this.bg});
  final List<_Stroke> strokes;
  final Color bg;

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      if (s.points.isEmpty) continue;
      if (s.kind == 'fill') {
        final center = Offset(s.points.first.dx * size.width, s.points.first.dy * size.height);
        canvas.drawCircle(
          center,
          size.shortestSide * 0.18,
          Paint()
            ..color = _fromHex(s.colorHex).withValues(alpha: 0.45)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
        );
        continue;
      }

      final paint = Paint()
        ..color = s.brush == 'eraser' ? bg : _fromHex(s.colorHex).withValues(alpha: s.brush == 'marker' ? 0.52 : 1.0)
        ..strokeWidth = s.brush == 'marker' ? s.size * 2.2 : s.size
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      if (s.brush == 'neon') {
        canvas.drawPath(
          _pathFor(s.points, size),
          Paint()
            ..color = _fromHex(s.colorHex).withValues(alpha: 0.45)
            ..strokeWidth = s.size * 2.6
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..style = PaintingStyle.stroke
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );
      }

      if (s.points.length == 1) {
        final p = Offset(s.points.first.dx * size.width, s.points.first.dy * size.height);
        canvas.drawCircle(p, paint.strokeWidth / 2, paint..style = PaintingStyle.fill);
      } else {
        canvas.drawPath(_pathFor(s.points, size), paint);
      }
    }
  }

  Path _pathFor(List<Offset> pts, Size size) {
    final path = Path()..moveTo(pts.first.dx * size.width, pts.first.dy * size.height);
    for (var i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx * size.width, pts[i].dy * size.height);
    }
    return path;
  }

  @override
  bool shouldRepaint(_BoardPainter old) => true;
}

