import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../../core/api_client.dart';
import '../../../core/app_state.dart';
import '../../../core/your_turn_round.dart';
import '../../../theme/pairzee_theme.dart';

/// Preview entry point. Mount only inside the opt-in Our World feature gate.
class YourTurnCard extends StatelessWidget {
  const YourTurnCard({
    super.key,
    required this.appState,
    this.load = ApiClient.loadYourTurn,
    this.submit = ApiClient.submitYourTurn,
  });

  final AppState appState;
  final YourTurnLoader load;
  final YourTurnSubmitter submit;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: appState,
    builder: (context, child) {
      final account = appState.user;
      final pair = appState.pair;
      final pairId = pair?.id;
      if (account == null || pairId == null || account.pairId != pairId) {
        return const SizedBox.shrink();
      }
      return _TurnContent(
        key: ValueKey((appState, account.id, pairId)),
        stillCurrent: () =>
            appState.user?.id == account.id &&
            appState.user?.pairId == pairId &&
            appState.pair?.id == pairId,
        pairId: pairId,
        drawsLeft: account.id.compareTo(pair!.partner.id) < 0,
        load: load,
        submit: submit,
      );
    },
  );
}

class _TurnContent extends StatefulWidget {
  const _TurnContent({
    super.key,
    required this.stillCurrent,
    required this.pairId,
    required this.drawsLeft,
    required this.load,
    required this.submit,
  });

  final bool Function() stillCurrent;
  final String pairId;
  final bool drawsLeft;
  final YourTurnLoader load;
  final YourTurnSubmitter submit;

  @override
  State<_TurnContent> createState() => _TurnContentState();
}

class _TurnContentState extends State<_TurnContent>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin<_TurnContent> {
  YourTurnRound? _round;
  bool _loading = false, _saving = false, _drawOpen = false;
  String? _error;
  final _strokes = <List<Offset>>[];
  int? _pointer;
  int _pointCount = 0;
  Timer? _nextDay;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_reload());
    _scheduleNextDay();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _nextDay?.cancel();
    _strokes.clear();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _scheduleNextDay();
      if (!_drawOpen) unawaited(_reload());
    } else {
      _nextDay?.cancel();
    }
  }

  // The server defines a UTC day. Refresh at its next boundary while the app
  // is active, but never interrupt someone who is still drawing a half.
  void _scheduleNextDay() {
    _nextDay?.cancel();
    final now = DateTime.now().toUtc();
    final next = DateTime.utc(now.year, now.month, now.day + 1);
    _nextDay = Timer(next.difference(now) + const Duration(seconds: 1), () {
      if (!_current) return;
      if (!_drawOpen) unawaited(_reload());
      _scheduleNextDay();
    });
  }

  @override
  bool get wantKeepAlive => true;

  bool get _current => mounted && widget.stillCurrent();

  void _accept(YourTurnRound round) {
    if (round.pairId != widget.pairId) {
      throw const FormatException('Invalid Your Turn pair');
    }
    if (_round?.day != round.day || round.submitted) {
      _strokes.clear();
      _pointer = null;
      _drawOpen = false;
      _pointCount = 0;
    }
    _round = round;
  }

  Future<void> _reload() async {
    if (_loading || _saving || !_current) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.load(widget.pairId);
      if (_current) setState(() => _accept(result));
    } catch (_) {
      if (_current) {
        setState(() => _error = 'Couldn’t load today’s task. Try again.');
      }
    } finally {
      if (_current) setState(() => _loading = false);
    }
  }

  Future<void> _send() async {
    final round = _round;
    if (round == null ||
        _saving ||
        _loading ||
        _strokes.isEmpty ||
        round.submitted ||
        !_current) {
      return;
    }
    final snapshot = YourTurnDrawing(_strokes);
    setState(() {
      _pointer = null;
      _saving = true;
      _error = null;
    });
    var refresh = false;
    try {
      final result = await widget.submit(widget.pairId, round.day, snapshot);
      if (!_current) return;
      if (!result.submitted || result.day != round.day) {
        throw const FormatException('Invalid Your Turn submission');
      }
      setState(() => _accept(result));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_current ||
            Scrollable.maybeOf(context) == null ||
            context.findRenderObject()?.attached != true) {
          return;
        }
        unawaited(
          Scrollable.ensureVisible(
            context,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 180),
            alignment: .16,
            curve: Curves.easeOutCubic,
          ),
        );
      });
    } on ApiError catch (e) {
      if (!_current) return;
      refresh = e.statusCode == 409;
      if (!refresh) {
        setState(() => _error = 'Couldn’t send your half. Try again.');
      }
    } catch (_) {
      if (_current) {
        setState(() => _error = 'Couldn’t send your half. Try again.');
      }
    } finally {
      if (_current) setState(() => _saving = false);
    }
    if (refresh) await _reload();
  }

  Offset _normalized(Offset point, Size size) => Offset(
    (point.dx / size.width).clamp(0.0, 1.0),
    (point.dy / size.height).clamp(0.0, 1.0),
  );

  Widget _drawingPad(BuildContext context) {
    final colors = PairzeeColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: 'Canvas for your half. Draw with one finger.',
          child: AspectRatio(
            aspectRatio: 1.45,
            child: LayoutBuilder(
              builder: (context, box) {
                final size = Size(box.maxWidth, box.maxHeight);
                return _DrawingSurface(
                  ink: colors.activePillInk,
                  strokes: [for (final s in _strokes) List.of(s)],
                  onDown: (e) {
                    if (_saving ||
                        _pointer != null ||
                        _strokes.length >= YourTurnDrawing.maxStrokes ||
                        _pointCount >= YourTurnDrawing.maxTotalPoints) {
                      return;
                    }
                    setState(() {
                      _pointer = e.pointer;
                      _strokes.add([_normalized(e.localPosition, size)]);
                      _pointCount++;
                    });
                  },
                  onMove: (e) {
                    if (_saving ||
                        _pointer != e.pointer ||
                        _strokes.isEmpty ||
                        _pointCount >= YourTurnDrawing.maxTotalPoints) {
                      return;
                    }
                    final stroke = _strokes.last;
                    if (stroke.length >= YourTurnDrawing.maxPointsPerStroke) {
                      return;
                    }
                    final next = _normalized(e.localPosition, size);
                    if ((next - stroke.last).distance < .008) return;
                    setState(() {
                      stroke.add(next);
                      _pointCount++;
                    });
                  },
                  onEnd: (e) {
                    if (_pointer == e.pointer) _pointer = null;
                  },
                );
              },
            ),
          ),
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed: _saving || _strokes.isEmpty
                  ? null
                  : () {
                      setState(() {
                        _pointer = null;
                        _pointCount -= _strokes.removeLast().length;
                      });
                    },
              child: const Text('Undo'),
            ),
            TextButton(
              onPressed: _saving
                  ? null
                  : () => setState(() {
                      _drawOpen = false;
                      _pointer = null;
                    }),
              child: const Text('Put away'),
            ),
          ],
        ),
        PairzeeGradientButton(
          label: 'Send my half',
          loading: _saving,
          onPressed: _strokes.isEmpty || _loading ? null : _send,
        ),
      ],
    );
  }

  Widget _preview(BuildContext context, String label, YourTurnDrawing drawing) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, textAlign: TextAlign.center),
        const SizedBox(height: 6),
        AspectRatio(
          aspectRatio: 1.45,
          child: Semantics(
            image: true,
            label: '$label drawing',
            child: _DrawingSurface(
              ink: PairzeeColors.of(context).activePillInk,
              strokes: drawing.strokes,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final round = _round;
    final title = Theme.of(context).textTheme.titleLarge;
    final body = Theme.of(context).textTheme.bodyMedium;
    final colors = PairzeeColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.glassSolid,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _TaskHeader(streak: _error == null ? round?.streak : null),
            const SizedBox(height: 6),
            if (_error != null) ...[
              Text(_error!, style: body, semanticsLabel: _error),
              const SizedBox(height: 6),
            ],
            if (round == null) ...[
              if (_loading)
                const PairzeeDotLoader(label: 'Opening today’s task'),
              if (!_loading)
                TextButton(onPressed: _reload, child: const Text('Try again')),
            ] else ...[
              Text(round.prompt, style: body),
              const SizedBox(height: 10),
              if (round.canReveal) ...[
                Text('Both halves are ready', style: title),
                const SizedBox(height: 10),
                AspectRatio(
                  aspectRatio: 2.9,
                  child: Semantics(
                    image: true,
                    label: 'Your completed shared picture',
                    child: _DrawingSurface(
                      key: const ValueKey('your-turn-combined-reveal'),
                      ink: colors.activePillInk,
                      strokes: combineYourTurnHalves(
                        widget.drawsLeft
                            ? round.ownDrawing!
                            : round.partnerDrawing!,
                        widget.drawsLeft
                            ? round.partnerDrawing!
                            : round.ownDrawing!,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Made by both of you',
                  textAlign: TextAlign.center,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: colors.ink2),
                ),
              ] else if (round.submitted) ...[
                Text(
                  round.partnerSubmitted
                      ? 'You both finished. Check again to load your picture.'
                      : 'Your half is in. Check back after your pair sends theirs.',
                  style: body,
                ),
                if (round.ownDrawing != null) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SizedBox(
                      width: 120,
                      child: _preview(context, 'Your half', round.ownDrawing!),
                    ),
                  ),
                ],
                TextButton(
                  onPressed: _loading ? null : _reload,
                  child: Text(_loading ? 'Checking…' : 'Check again'),
                ),
              ] else if (_drawOpen) ...[
                Text(
                  widget.drawsLeft
                      ? 'You’re drawing the left half.'
                      : 'You’re drawing the right half.',
                  style: title,
                ),
                const SizedBox(height: 4),
                Text(
                  'Your pair won’t see your half until both of you send one.',
                  style: body,
                ),
                const SizedBox(height: 8),
                _drawingPad(context),
              ] else ...[
                Text(
                  widget.drawsLeft
                      ? 'Draw the left half.'
                      : 'Draw the right half.',
                  style: body,
                ),
                const SizedBox(height: 4),
                Text(
                  'The full picture appears when you both finish.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (round.partnerSubmitted)
                  Text(
                    'Your pair sent their half. Add yours to reveal both.',
                    style: body,
                  ),
                const SizedBox(height: 8),
                PairzeeGradientButton(
                  label: _strokes.isEmpty ? 'Draw my half' : 'Resume drawing',
                  icon: Icons.brush_outlined,
                  onPressed: _loading
                      ? null
                      : () => setState(() => _drawOpen = true),
                ),
                if (_error != null)
                  TextButton(
                    onPressed: _reload,
                    child: const Text('Try again'),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// The streak belongs to the pair, not either person's game score. All values
/// come from the current authorized round; loading legacy servers display the
/// task alone, not a fabricated counter.
class _TaskHeader extends StatelessWidget {
  const _TaskHeader({required this.streak});

  final YourTurnStreak? streak;

  @override
  Widget build(BuildContext context) {
    final colors = PairzeeColors.of(context);
    final text = Theme.of(context).textTheme;
    final tally = streak;
    final completed = tally?.completedToday == true;
    final accent = colors.isDark
        ? const Color(0xFFD6C7FF)
        : const Color(0xFF6C48A9);
    final successInk = colors.isDark
        ? const Color(0xFFACE9D5)
        : const Color(0xFF28725A);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 5,
          children: [
            Semantics(
              header: true,
              child: Text('Today’s Task', style: text.titleLarge),
            ),
            if (tally != null)
              Semantics(
                key: const ValueKey('today-task-streak'),
                label:
                    'Shared task streak: ${tally.currentDays} '
                    '${tally.currentDays == 1 ? 'day' : 'days'}. '
                    'Best: ${tally.bestDays} '
                    '${tally.bestDays == 1 ? 'day' : 'days'}.',
                child: ExcludeSemantics(
                  child: AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      gradient: LinearGradient(
                        colors: [
                          (completed ? successInk : accent).withValues(
                            alpha: .15,
                          ),
                          (completed ? successInk : accent).withValues(
                            alpha: .07,
                          ),
                        ],
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.local_fire_department_rounded,
                          size: 17,
                          color: completed ? successInk : accent,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            '${tally.currentDays}-day streak',
                            style: text.labelMedium?.copyWith(
                              color: completed ? successInk : accent,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (tally != null) ...[
          const SizedBox(height: 5),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (completed) ...[
                Icon(
                  Icons.check_circle_outline_rounded,
                  color: successInk,
                  size: 15,
                ),
                const SizedBox(width: 5),
              ],
              Expanded(
                child: Text(
                  completed
                      ? 'Today’s streak counted!'
                      : tally.currentDays == 0
                      ? 'Finish together to start a streak.'
                      : 'Finish together to add a day.',
                  key: const ValueKey('today-task-streak-caption'),
                  style: text.bodySmall?.copyWith(
                    color: completed ? successInk : colors.ink2,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
        ],
      ],
    );
  }
}

/// Each drawing uses coordinates local to its own half. Place the left and
/// right strokes into a single shared normalized canvas without modifying them.
List<List<Offset>> combineYourTurnHalves(
  YourTurnDrawing left,
  YourTurnDrawing right,
) => [
  for (final stroke in left.strokes)
    [for (final p in stroke) Offset(p.dx * .5, p.dy)],
  for (final stroke in right.strokes)
    [for (final p in stroke) Offset(.5 + p.dx * .5, p.dy)],
];

class _DrawingSurface extends StatelessWidget {
  const _DrawingSurface({
    super.key,
    required this.ink,
    required this.strokes,
    this.onDown,
    this.onMove,
    this.onEnd,
  });

  final Color ink;
  final List<List<Offset>> strokes;
  final PointerDownEventListener? onDown;
  final PointerMoveEventListener? onMove;
  final void Function(PointerEvent)? onEnd;

  @override
  Widget build(BuildContext context) {
    final colors = PairzeeColors.of(context);
    final canvas = ClipRRect(
      borderRadius: BorderRadius.circular(13),
      child: ColoredBox(
        color: colors.glass2,
        child: CustomPaint(
          painter: _DrawingPainter(ink, strokes),
          size: Size.infinite,
        ),
      ),
    );
    if (onDown == null) return canvas;

    // The drawing surface wins the gesture arena so the containing Pair Space
    // list stays put while a finger is drawing. Outside the canvas still scrolls.
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        EagerGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
              EagerGestureRecognizer.new,
              (_) {},
            ),
      },
      child: Listener(
        key: const ValueKey('your-turn-canvas'),
        onPointerDown: onDown,
        onPointerMove: onMove,
        onPointerUp: onEnd,
        onPointerCancel: onEnd,
        behavior: HitTestBehavior.opaque,
        child: canvas,
      ),
    );
  }
}

class _DrawingPainter extends CustomPainter {
  const _DrawingPainter(this.ink, this.strokes);
  final Color ink;
  final List<List<Offset>> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = ink
      ..strokeWidth = (size.shortestSide / 44).clamp(1.5, 4.0)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    Offset local(Offset p) => Offset(p.dx * size.width, p.dy * size.height);
    for (final stroke in strokes) {
      if (stroke.isEmpty) continue;
      if (stroke.length == 1) {
        paint.style = PaintingStyle.fill;
        canvas.drawCircle(local(stroke.first), paint.strokeWidth / 2, paint);
      } else {
        final first = local(stroke.first);
        final path = Path()..moveTo(first.dx, first.dy);
        for (final point in stroke.skip(1).map(local)) {
          path.lineTo(point.dx, point.dy);
        }
        paint.style = PaintingStyle.stroke;
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DrawingPainter oldDelegate) =>
      ink != oldDelegate.ink || strokes != oldDelegate.strokes;
}
