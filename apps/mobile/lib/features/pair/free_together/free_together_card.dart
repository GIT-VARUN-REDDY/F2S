import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/api_client.dart';
import '../../../core/app_state.dart';
import '../../../core/free_together.dart';
import '../../../theme/pairzee_theme.dart';
import '../pair_surface.dart';

final _clock = Stopwatch()..start();
Duration _monotonicNow() => _clock.elapsed;

/// Availability is always opt-in. This card never uses presence, chat
/// activity or location as evidence anyone is free.
class FreeTogetherCard extends StatelessWidget {
  const FreeTogetherCard({
    super.key,
    required this.appState,
    required this.onOpenHangout,
    this.load = ApiClient.loadFreeTogether,
    this.submit = ApiClient.setFreeTogether,
    this.now = _monotonicNow,
  });

  final AppState appState;
  final VoidCallback onOpenHangout;
  final FreeTogetherLoader load;
  final FreeTogetherSubmitter submit;
  final Duration Function() now;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: appState,
    builder: (context, _) {
      final user = appState.user;
      final pair = appState.pair;
      if (user == null || pair == null || user.pairId != pair.id) {
        return const SizedBox.shrink();
      }
      return _FreeTogetherContent(
        key: ValueKey((appState, user.id, pair.id)),
        appState: appState,
        userId: user.id,
        pairId: pair.id,
        onOpenHangout: onOpenHangout,
        load: load,
        submit: submit,
        now: now,
      );
    },
  );
}

class _FreeTogetherContent extends StatefulWidget {
  const _FreeTogetherContent({
    super.key,
    required this.appState,
    required this.userId,
    required this.pairId,
    required this.onOpenHangout,
    required this.load,
    required this.submit,
    required this.now,
  });

  final AppState appState;
  final String userId;
  final String pairId;
  final VoidCallback onOpenHangout;
  final FreeTogetherLoader load;
  final FreeTogetherSubmitter submit;
  final Duration Function() now;

  @override
  State<_FreeTogetherContent> createState() => _FreeTogetherContentState();
}

typedef _Mutation = ({int? minutes, String id});

class _FreeTogetherContentState extends State<_FreeTogetherContent>
    with WidgetsBindingObserver {
  FreeTogetherStatus? _status;
  Duration _requestStarted = Duration.zero;
  Duration _ownTotal = Duration.zero;
  Duration _sharedTotal = Duration.zero;
  Timer? _ticks;
  bool _busy = false;
  bool _picking = false;
  bool _foreground = true;
  bool _refreshQueued = false;
  bool _obsolete = true;
  bool _unsupported = false;
  bool _error = false;
  int _revision = 0;
  bool _connected = false;
  bool _visible = false;
  _Mutation? _failedMutation;
  int _selected = 15;
  int _secondsSincePoll = 0;
  bool _wasFree = false;
  bool _wasShared = false;

  bool get _current =>
      mounted &&
      widget.appState.user?.id == widget.userId &&
      widget.appState.user?.pairId == widget.pairId &&
      widget.appState.pair?.id == widget.pairId;

  bool get _showing =>
      widget.appState.activeTab == 1 && !widget.appState.pairHangoutOpen;

  Duration _remaining(Duration? window) {
    if (window == null) return Duration.zero;
    final elapsed = widget.now() - _requestStarted;
    final left = window - (elapsed.isNegative ? Duration.zero : elapsed);
    return left.isNegative ? Duration.zero : left;
  }

  Duration get _ownRemaining => _remaining(_status?.myWindow);
  Duration get _sharedRemaining => _remaining(_status?.sharedWindow);
  bool get _isFree => _ownRemaining > Duration.zero;
  bool get _isMatched =>
      !_obsolete && !_error && _isFree && _sharedRemaining > Duration.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _revision = widget.appState.freeTogetherRevision;
    _connected = widget.appState.socketConnected;
    _visible = _showing;
    widget.appState.addListener(_onAppState);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _ticks?.cancel();
    widget.appState.removeListener(_onAppState);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _FreeTogetherContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appState != widget.appState) {
      oldWidget.appState.removeListener(_onAppState);
      widget.appState.addListener(_onAppState);
      _revision = widget.appState.freeTogetherRevision;
      _connected = widget.appState.socketConnected;
      _visible = _showing;
      _invalidate();
    }
  }

  void _onAppState() {
    if (!_current) {
      _ticks?.cancel();
      return;
    }
    final revision = widget.appState.freeTogetherRevision;
    final connected = widget.appState.socketConnected;
    final visible = _showing;
    final shouldRefresh =
        _revision != revision ||
        _connected != connected ||
        (!_visible && visible);
    _revision = revision;
    _connected = connected;
    _visible = visible;
    if (shouldRefresh) {
      _invalidate();
    } else {
      _scheduleTicks();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      _invalidate();
    } else {
      _foreground = false;
      _ticks?.cancel();
      _ticks = null;
      _obsolete = true;
    }
  }

  void _invalidate() {
    if (!_current) return;
    // A socket hint says the saved state changed, not that there is a match.
    // Hide an old match until the authorized read confirms it again.
    setState(() => _obsolete = true);
    unawaited(_refresh());
  }

  void _scheduleTicks() {
    final shouldTick =
        _current && _foreground && _showing && _isFree && !_unsupported;
    if (!shouldTick) {
      _ticks?.cancel();
      _ticks = null;
      return;
    }
    _ticks ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_current) {
        _ticks?.cancel();
        return;
      }
      setState(() {});
      // Confirm each boundary crossing once. A delayed cleanup on the server
      // cannot cause repeated reads of an already-expired shared window.
      final free = _isFree;
      final shared = _sharedRemaining > Duration.zero;
      final justExpired = (_wasFree && !free) || (_wasShared && !shared);
      _wasFree = free;
      _wasShared = shared;
      // Socket events drive immediate refreshes; this bounded read fallback
      // covers missed events, even if a device temporarily loses its socket.
      final pollEvery = _connected ? 30 : 15;
      if (justExpired || ++_secondsSincePoll >= pollEvery) {
        _secondsSincePoll = 0;
        if (!_busy) unawaited(_refresh());
      }
      _scheduleTicks();
    });
  }

  Future<void> _refresh() async {
    if (!_current || !_foreground) return;
    if (_busy) {
      _refreshQueued = true;
      return;
    }
    await _operate();
  }

  Future<void> _operate({_Mutation? mutation}) async {
    if (!_current || _busy) return;
    final started = widget.now();
    setState(() {
      _busy = true;
      _error = false;
      _unsupported = false;
      if (mutation != null) _obsolete = true;
    });
    try {
      final status = mutation == null
          ? await widget.load(widget.pairId)
          : await widget.submit(widget.pairId, mutation.minutes, mutation.id);
      if (!_current) return;
      if (status.pairId != widget.pairId) {
        throw const FormatException('Mismatched pair');
      }
      setState(() {
        if (_status?.myUntil != status.myUntil) _ownTotal = status.myWindow;
        if (_status?.matchId != status.matchId ||
            _status?.overlapUntil != status.overlapUntil) {
          _sharedTotal = status.sharedWindow;
        }
        _status = status;
        // Subtract the full network round trip to err on the safe side.
        _requestStarted = started;
        _obsolete = _refreshQueued || !_foreground;
        _error = false;
        _secondsSincePoll = 0;
        _wasFree = _isFree;
        _wasShared = _sharedRemaining > Duration.zero;
        _failedMutation = null;
        if (mutation != null || _isFree) _picking = false;
      });
    } catch (error) {
      if (!_current) return;
      setState(() {
        _obsolete = true;
        _error = true;
        if (mutation != null) _failedMutation = mutation;
        _unsupported = error is ApiError && error.statusCode == 404;
      });
    } finally {
      if (_current) {
        setState(() => _busy = false);
        _scheduleTicks();
        if (_refreshQueued) {
          _refreshQueued = false;
          unawaited(_refresh());
        }
      }
    }
  }

  Future<void> _submit(int? minutes) async {
    if (!_current || _busy) return;
    final old = _failedMutation;
    final mutation = old != null && old.minutes == minutes
        ? old
        : (minutes: minutes, id: freeTogetherRequestId());
    await _operate(mutation: mutation);
  }

  String _shortTime(Duration value) {
    final seconds = (value.inMilliseconds / 1000).ceil().clamp(0, 1860);
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final text = Theme.of(context).textTheme;
    final matched = _isMatched;
    final free = _isFree;
    final loading = _status == null && _busy;
    final canStart = !_busy && !_unsupported && !_error && !free;
    final selecting = _picking && !free && !_error;
    final activeAccent = matched
        ? (c.isDark ? const Color(0xFFA7E4CE) : const Color(0xFF246D57))
        : (c.isDark ? const Color(0xFFD6C7FF) : const Color(0xFF6949AA));
    final transition = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 230);

    return AnimatedContainer(
      duration: transition,
      curve: Curves.easeOutCubic,
      decoration: pairCinematicGlass(c, radius: 22).copyWith(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
              activeAccent.withValues(alpha: c.isDark ? .12 : .10),
              c.glassSolid,
            ),
            c.glassSolid.withValues(alpha: .85),
            Color.alphaBlend(
              c.cross.withValues(alpha: c.isDark ? .13 : .08),
              c.glassSolid,
            ),
          ],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(13, 12, 13, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _TogetherMark(color: activeAccent, matched: matched),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        'Free Together',
                        style: text.titleMedium?.copyWith(
                          color: c.ink,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.35,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      loading
                          ? 'Checking availability…'
                          : _unsupported
                          ? 'Not available just yet.'
                          : _error
                          ? 'Couldn’t confirm your availability.'
                          : matched
                          ? 'You both made time. 💜'
                          : free
                          ? (_obsolete
                                ? 'Checking your shared moment…'
                                : 'We’ll tell you when you’re both free.')
                          : 'Find a moment you’re both free.',
                      style: text.bodySmall?.copyWith(color: c.ink2),
                    ),
                  ],
                ),
              ),
              if (free && !_error)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: activeAccent.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Semantics(
                    label:
                        '${(matched ? _sharedRemaining : _ownRemaining).inMinutes} minutes remaining',
                    child: ExcludeSemantics(
                      child: Text(
                        _shortTime(matched ? _sharedRemaining : _ownRemaining),
                        style: text.labelLarge?.copyWith(
                          color: activeAccent,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                )
              else if (!loading && !_picking && canStart)
                _GlassAction(
                  label: 'I’m free',
                  accent: activeAccent,
                  onPressed: () => setState(() => _picking = true),
                ),
            ],
          ),
          AnimatedSize(
            duration: transition,
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selecting) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Pick a time. We only notify you when you’re both free.',
                    style: text.labelMedium?.copyWith(color: c.ink2),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      for (final (i, duration) in [5, 15, 30].indexed) ...[
                        if (i != 0) const SizedBox(width: 6),
                        Expanded(
                          child: ChoiceChip(
                            key: ValueKey('free-together-$duration'),
                            label: SizedBox(
                              width: double.infinity,
                              child: Text(
                                '$duration min',
                                textAlign: TextAlign.center,
                              ),
                            ),
                            labelStyle: text.labelMedium?.copyWith(
                              color: _selected == duration
                                  ? activeAccent
                                  : c.ink,
                              fontWeight: FontWeight.w700,
                            ),
                            labelPadding: const EdgeInsets.symmetric(
                              horizontal: 3,
                            ),
                            showCheckmark: false,
                            selected: _selected == duration,
                            selectedColor: activeAccent.withValues(alpha: .17),
                            backgroundColor: c.glass2,
                            side: BorderSide(
                              color: _selected == duration
                                  ? activeAccent.withValues(alpha: .30)
                                  : c.edge,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            onSelected: _busy
                                ? null
                                : (_) => setState(() => _selected = duration),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() => _picking = false),
                        child: const Text('Not now'),
                      ),
                      const Spacer(),
                      _GlassAction(
                        label: _busy ? 'Saving…' : 'Make time',
                        accent: activeAccent,
                        onPressed: _busy
                            ? null
                            : () => unawaited(_submit(_selected)),
                      ),
                    ],
                  ),
                ] else if (free && !_error) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      minHeight: 3,
                      value:
                          ((matched ? _sharedRemaining : _ownRemaining)
                                      .inMilliseconds /
                                  (matched ? _sharedTotal : _ownTotal)
                                      .inMilliseconds
                                      .clamp(1, 1860000))
                              .clamp(0.0, 1.0)
                              .toDouble(),
                      backgroundColor: activeAccent.withValues(alpha: .10),
                      color: activeAccent.withValues(alpha: .76),
                    ),
                  ),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => unawaited(_submit(null)),
                        child: Text(_busy ? 'Checking…' : 'End availability'),
                      ),
                      if (matched)
                        _GlassAction(
                          label: 'Hang out',
                          accent: activeAccent,
                          onPressed: _busy || !_isMatched
                              ? null
                              : () {
                                  if (_current && _isMatched) {
                                    widget.onOpenHangout();
                                  }
                                },
                        ),
                      if (!matched)
                        Text(
                          'Just for you two',
                          style: text.bodySmall?.copyWith(color: c.ink3),
                        ),
                    ],
                  ),
                ] else if (_error) ...[
                  Wrap(
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (_failedMutation != null || free)
                        TextButton(
                          onPressed: _busy || _unsupported
                              ? null
                              : () => unawaited(_submit(null)),
                          child: const Text('End availability'),
                        ),
                      TextButton.icon(
                        onPressed: _busy
                            ? null
                            : () {
                                final failed = _failedMutation;
                                unawaited(
                                  failed == null
                                      ? _refresh()
                                      : _submit(failed.minutes),
                                );
                              },
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Try again'),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TogetherMark extends StatelessWidget {
  const _TogetherMark({required this.color, required this.matched});

  final Color color;
  final bool matched;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 43,
      height: 43,
      decoration: BoxDecoration(
        color: color.withValues(alpha: .11),
        borderRadius: BorderRadius.circular(15),
      ),
      child: CustomPaint(painter: _TogetherMarkPaint(color, matched)),
    ),
  );
}

class _TogetherMarkPaint extends CustomPainter {
  const _TogetherMarkPaint(this.color, this.matched);

  final Color color;
  final bool matched;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final left = center.translate(-6, 0);
    final right = center.translate(6, 0);
    final fill = Paint()..color = color.withValues(alpha: matched ? .24 : .10);
    final ring = Paint()
      ..color = color
      ..strokeWidth = 1.85
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(left, 9, fill);
    canvas.drawCircle(right, 9, fill);
    canvas.drawCircle(left, 9, ring);
    canvas.drawCircle(right, 9, ring);
    final dot = Paint()..color = color;
    canvas.drawCircle(left, 1.8, dot);
    canvas.drawCircle(right, 1.8, dot);
    if (matched) canvas.drawCircle(center, 2.3, dot);
  }

  @override
  bool shouldRepaint(covariant _TogetherMarkPaint oldDelegate) =>
      oldDelegate.color != color || oldDelegate.matched != matched;
}

class _GlassAction extends StatelessWidget {
  const _GlassAction({
    required this.label,
    required this.accent,
    required this.onPressed,
  });

  final String label;
  final Color accent;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      foregroundColor: accent,
      backgroundColor: accent.withValues(alpha: .12),
      minimumSize: const Size(64, 44),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    ),
    child: Text(
      label,
      textAlign: TextAlign.center,
      style: const TextStyle(fontWeight: FontWeight.w800),
    ),
  );
}
