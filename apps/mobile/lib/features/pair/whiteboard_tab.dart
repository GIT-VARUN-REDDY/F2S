import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/app_state.dart';
import '../../theme/pairzee_theme.dart';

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
  final List<_Stroke> _strokes = [];
  String _colorHex = '#ee4a73';
  double _size = 5;
  String _brush = 'pen';
  String _mode = 'stroke'; // 'stroke' | 'fill'
  _Stroke? _active;
  StreamSubscription? _sub1;
  StreamSubscription? _sub2;
  StreamSubscription? _sub3;

  static const _palette = [
    '#f6f5ff',
    '#46e3d2',
    '#9a86ff',
    '#ff7e95',
    '#ffc866',
    '#5fe3a1',
    '#15133a',
  ];

  @override
  void initState() {
    super.initState();
    _sync();
    _sub1 = widget.appState.onBoardStroke.listen((chunk) {
      if (!mounted) return;
      setState(() => _applyChunk(chunk));
    });
    _sub2 = widget.appState.onBoardUndo.listen((raw) {
      if (!mounted) return;
      final id = raw['id'] as String?;
      if (id != null) setState(() => _strokes.removeWhere((s) => s.id == id));
    });
    _sub3 = widget.appState.onBoardClear.listen((_) {
      if (mounted) setState(() => _strokes.clear());
    });
  }

  @override
  void dispose() {
    _sub1?.cancel();
    _sub2?.cancel();
    _sub3?.cancel();
    super.dispose();
  }

  void _sync() {
    widget.appState.socket?.emitWithAck('board:sync', null, ack: (resp) {
      if (!mounted || resp is! Map || resp['ok'] != true) return;
      final list = (resp['data'] as List?) ?? [];
      setState(() {
        _strokes.clear();
        for (final item in list.whereType<Map<String, dynamic>>()) {
          _applyChunk(item);
        }
      });
    });
  }

  void _applyChunk(Map<String, dynamic> c) {
    final id = (c['id'] as String?) ?? '';
    final pts = ((c['points'] as List?) ?? [])
        .map((p) => Offset(((p as List)[0] as num).toDouble(), (p[1] as num).toDouble()))
        .toList();
    final existing = _strokes.where((s) => s.id == id).firstOrNull;
    if (existing != null) {
      existing.points.addAll(pts);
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
    widget.appState.socket?.emit('board:stroke', {
      'id': s.id,
      'color': s.colorHex,
      'size': s.size,
      'brush': s.brush,
      'kind': s.kind,
      'points': pts.map((o) => [o.dx.clamp(0.0, 1.0), o.dy.clamp(0.0, 1.0)]).toList(),
      'done': done,
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return LiquidGlassCard(
      strong: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Colors section
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ..._palette.map((hex) {
                final on = _colorHex == hex && _brush != 'eraser';
                return GestureDetector(
                  onTap: () => setState(() {
                    _colorHex = hex;
                    if (_brush == 'eraser') _brush = 'pen';
                  }),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _fromHex(hex),
                      border: Border.all(color: on ? Colors.white : Colors.white30, width: on ? 2.5 : 1),
                    ),
                  ),
                );
              }),
              ActionChip(
                label: const Text('Undo'),
                onPressed: () => widget.appState.socket?.emit('board:undo'),
              ),
              ActionChip(
                label: const Text('Clear'),
                onPressed: () => widget.appState.socket?.emit('board:clear'),
              ),
              ActionChip(
                label: const Text('Save PNG'),
                onPressed: () async {
                  try {
                    final boundary = _boardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
                    if (boundary == null) return;
                    final img = await boundary.toImage(pixelRatio: 2.0);
                    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
                    if (bytes == null) return;
                    final dir = await getTemporaryDirectory();
                    final file = File('${dir.path}/pairzee-drawing-${DateTime.now().millisecondsSinceEpoch}.png');
                    await file.writeAsBytes(bytes.buffer.asUint8List());
                    await Share.shareXFiles([XFile(file.path)], text: 'Drawn together on Pairzee');
                  } catch (_) {}
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Brush & Fill section
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ...['pen', 'marker', 'neon', 'eraser'].map(
                  (b) => Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(b[0].toUpperCase() + b.substring(1)),
                      selected: _mode == 'stroke' && _brush == b,
                      onSelected: (_) => setState(() {
                        _mode = 'stroke';
                        _brush = b;
                      }),
                    ),
                  ),
                ),
                ChoiceChip(
                  label: const Text('Fill loop'),
                  selected: _mode == 'fill',
                  onSelected: (_) => setState(() => _mode = 'fill'),
                ),
                const SizedBox(width: 8),
                ...[3.0, 6.0, 12.0].map(
                  (sz) => IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _size = sz),
                    icon: Container(
                      width: sz + 4,
                      height: sz + 4,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _size == sz ? c.tide : c.ink2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          AspectRatio(
            aspectRatio: 4 / 4.4,
            child: LayoutBuilder(
              builder: (ctx, box) {
                Offset toNorm(Offset p) => Offset((p.dx / box.maxWidth).clamp(0.0, 1.0), (p.dy / box.maxHeight).clamp(0.0, 1.0));
                return ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    decoration: BoxDecoration(
                      color: c.isDark ? const Color(0xCC0D0B22) : Colors.white.withValues(alpha: 0.9),
                      border: Border.all(color: c.edge),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: GestureDetector(
                      onTapDown: _mode == 'fill'
                          ? (d) {
                              final pt = toNorm(d.localPosition);
                              final s = _Stroke(
                                id: '${DateTime.now().microsecondsSinceEpoch}',
                                colorHex: _colorHex,
                                size: _size,
                                brush: 'pen',
                                kind: 'fill',
                                points: [pt],
                                by: widget.appState.user!.id,
                              );
                              setState(() => _strokes.add(s));
                              _emitStroke(s, [pt], done: true);
                            }
                          : null,
                      onPanStart: _mode == 'fill'
                          ? null
                          : (d) {
                              final pt = toNorm(d.localPosition);
                              final s = _Stroke(
                                id: '${DateTime.now().microsecondsSinceEpoch}',
                                colorHex: _colorHex,
                                size: _size,
                                brush: _brush,
                                kind: 'stroke',
                                points: [pt],
                                by: widget.appState.user!.id,
                              );
                              setState(() {
                                _active = s;
                                _strokes.add(s);
                              });
                              _emitStroke(s, [pt]);
                            },
                      onPanUpdate: _mode == 'fill'
                          ? null
                          : (d) {
                              final s = _active;
                              if (s == null) return;
                              final pt = toNorm(d.localPosition);
                              setState(() => s.points.add(pt));
                              _emitStroke(s, [pt]);
                            },
                      onPanEnd: _mode == 'fill'
                          ? null
                          : (_) {
                              final s = _active;
                              if (s != null && s.points.isNotEmpty) {
                                _emitStroke(s, [s.points.last], done: true);
                              }
                              _active = null;
                            },
                      child: RepaintBoundary(
                        key: _boardKey,
                        child: CustomPaint(
                          painter: _BoardPainter(strokes: List.of(_strokes), bg: c.isDark ? const Color(0xFF0D0B22) : Colors.white),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                  ),
                );
              },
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

