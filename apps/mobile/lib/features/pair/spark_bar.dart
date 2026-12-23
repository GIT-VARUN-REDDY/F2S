import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/models.dart' show kEmojiBursts;
import '../../theme/pairzee_theme.dart';

/// Keep in sync with the realtime spark schema. No text, standalone
/// modifiers, or multiple glyphs are accepted.
abstract final class SparkPreferences {
  static const maxCustom = 6;
  static const _unit =
      r'(?:\p{Emoji_Modifier_Base}\uFE0F?\p{Emoji_Modifier}|\p{Extended_Pictographic}\uFE0F?)';
  static final _pattern = RegExp(
    '^(?:$_unit(?:\\u200D$_unit){0,7}|'
    r'\p{Regional_Indicator}{2}|[#*0-9]\uFE0F?\u20E3|'
    r'\u{1F3F4}[\u{E0061}-\u{E007A}]{2,7}\u{E007F})$',
    unicode: true,
  );

  static String? parse(Object? input) {
    if (input is! String || input.isEmpty || input.length > 32 ||
        input != input.trim() || !_pattern.hasMatch(input)) {
      return null;
    }
    return input;
  }

  static String _identity(String emoji) => emoji.replaceAll('\uFE0F', '');

  static List<String> shortcuts(Iterable<String> values) {
    final seen = kEmojiBursts.map(_identity).toSet();
    return values
        .map(parse)
        .whereType<String>()
        .where((emoji) => seen.add(_identity(emoji)))
        .take(maxCustom)
        .toList(growable: false);
  }

  static String _key(String userId) => 'pairzee.custom_sparks.$userId';

  static Future<List<String>> load(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    return shortcuts(prefs.getStringList(_key(userId)) ?? const []);
  }

  static Future<bool> save(String userId, List<String> values) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.setStringList(_key(userId), shortcuts(values));
  }
}

class PairzeeSparkBar extends StatefulWidget {
  const PairzeeSparkBar({
    super.key, required this.userId, required this.onSend,
    this.canSend = true, this.onHoldChanged, this.roomy = 0,
  });

  final String? userId;
  final bool canSend;
  final double roomy;
  final ValueChanged<bool>? onHoldChanged;
  final ValueChanged<String> onSend;

  @override
  State<PairzeeSparkBar> createState() => _PairzeeSparkBarState();
}

class _PairzeeSparkBarState extends State<PairzeeSparkBar>
    with WidgetsBindingObserver {
  List<String> _custom = const [];
  bool _ready = false;
  bool _saving = false;
  int _scope = 0;
  String? _heldEmoji;
  Offset _finger = Offset.zero;
  OverlayEntry? _trailOverlay;
  Timer? _holdTimer, _fadeTimer;
  int _particleId = 0;
  final _particles = <({int id, Offset point, String emoji})>[];

  // 300 ms between network sends deliberately stays below the server's
  // 4-per-second limiter; local particles are smoother without extra traffic.
  static const _trailInterval = Duration(milliseconds: 75);
  static const _trailLifetime = Duration(milliseconds: 650);

  Offset _inOverlay(Offset global) {
    final render = Overlay.of(context, rootOverlay: true).context.findRenderObject();
    return render is RenderBox ? render.globalToLocal(global) : global;
  }

  void _startHold(String emoji, LongPressStartDetails details) {
    if (_heldEmoji != null || !widget.canSend || widget.userId == null) return;
    _fadeTimer?.cancel();
    _fadeTimer = null;
    _removeOverlay();
    _heldEmoji = emoji;
    _finger = _inOverlay(details.globalPosition);
    widget.onHoldChanged?.call(true);
    _particles.clear();
    _trailOverlay = OverlayEntry(builder: _buildTrail);
    Overlay.of(context, rootOverlay: true).insert(_trailOverlay!);
    _addParticle();
    widget.onSend(emoji);
    _holdTimer = Timer.periodic(_trailInterval, (timer) {
      if (!mounted || !widget.canSend || widget.userId == null || _heldEmoji != emoji) {
        _stopHold(immediate: true);
        return;
      }
      _addParticle();
      if (timer.tick % 4 == 0) widget.onSend(emoji);
    });
  }

  void _addParticle({Offset? point}) {
    final emoji = _heldEmoji;
    if (emoji == null) return;
    if (_particles.length >= 10) _particles.removeAt(0);
    _particles.add((id: ++_particleId, point: point ?? _finger, emoji: emoji));
    _trailOverlay?.markNeedsBuild();
  }

  void _moveHold(String emoji, LongPressMoveUpdateDetails details) {
    if (_heldEmoji != emoji) return;
    final next = _inOverlay(details.globalPosition);
    final distance = (next - _finger).distance;
    // A fast swipe should leave a continuous visual trail without extra sends.
    if (distance > 16 && !MediaQuery.disableAnimationsOf(context)) {
      final steps = (distance / 24).ceil().clamp(1, 6);
      for (var i = 1; i <= steps; i++) {
        _addParticle(point: Offset.lerp(_finger, next, i / steps)!);
      }
    }
    _finger = next;
    _trailOverlay?.markNeedsBuild();
  }

  Widget _buildTrail(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: Stack(fit: StackFit.expand, children: [
            if (!reduced)
              for (final particle in _particles)
                Positioned(
                  key: ValueKey('spark-particle-${particle.id}'),
                  left: particle.point.dx - 20,
                  top: particle.point.dy - 45,
                  width: 40, height: 40,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: _trailLifetime,
                    builder: (context, value, child) => Transform.translate(
                      offset: Offset(
                        (particle.id.isEven ? 16 : -16) * value,
                        -56 * value,
                      ),
                      child: Opacity(
                        opacity: (1 - value).clamp(0.0, 1.0),
                        child: Transform.scale(scale: 1 - .35 * value, child: child),
                      ),
                    ),
                    child: Center(child: Text(particle.emoji,
                      style: pairzeeEmojiStyle.copyWith(inherit: false, color: Colors.white, decoration: TextDecoration.none, fontSize: 26))),
                  ),
                ),
            if (_heldEmoji != null)
              Positioned(
                left: _finger.dx - 24, top: _finger.dy - 48,
                child: SizedBox(
                  key: const ValueKey('spark-follow-finger'),
                  width: 48, height: 48,
                  child: Center(child: Text(_heldEmoji!,
                    style: pairzeeEmojiStyle.copyWith(inherit: false, color: Colors.white, decoration: TextDecoration.none, fontSize: 32))),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  void _removeOverlay() {
    final entry = _trailOverlay;
    _trailOverlay = null;
    if (entry != null) {
      entry.remove();
      entry.dispose();
    }
    _particles.clear();
  }

  void _stopHold({bool immediate = false}) {
    _holdTimer?.cancel();
    _holdTimer = null;
    final wasHolding = _heldEmoji != null;
    _heldEmoji = null;
    if (wasHolding) widget.onHoldChanged?.call(false);
    _fadeTimer?.cancel();
    _fadeTimer = null;
    if (immediate) {
      _removeOverlay();
    } else if (_trailOverlay != null) {
      _trailOverlay!.markNeedsBuild();
      _fadeTimer = Timer(_trailLifetime, _removeOverlay);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _stopHold(immediate: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopHold(immediate: true);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void didUpdateWidget(covariant PairzeeSparkBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId || !widget.canSend) {
      _stopHold(immediate: true);
    }
    if (oldWidget.userId != widget.userId) _load();
  }

  Future<void> _load() async {
    final id = widget.userId;
    final scope = ++_scope;
    _custom = const [];
    _ready = _saving = false;
    if (id == null) return;
    List<String> custom;
    try {
      custom = await SparkPreferences.load(id);
    } catch (_) {
      custom = const [];
    }
    if (!mounted || scope != _scope) return;
    setState(() {
      _custom = custom;
      _ready = true;
    });
  }

  Future<void> _edit() async {
    final id = widget.userId;
    if (id == null || !_ready || _saving) return;
    final scope = _scope;
    final next = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _SparkEditor(initial: _custom),
    );
    if (!mounted || scope != _scope || next == null) return;
    setState(() => _saving = true);
    var saved = false;
    try {
      saved = await SparkPreferences.save(id, next);
    } catch (_) {
      // Keep the last saved set if preferences could not be written.
    }
    if (!mounted || scope != _scope) return;
    setState(() {
      _saving = false;
      if (saved) _custom = next;
    });
    if (!saved) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
        content: Text('Couldn’t save your sparks. Try again.'),
      ));
    }
  }

  Widget _sparkButton(String emoji, {required double width}) => SizedBox(
    width: width,
    height: 48,
    child: Tooltip(
      message: 'Send $emoji',
      triggerMode: TooltipTriggerMode.manual,
      child: Listener(
        onPointerCancel: (_) {
          if (_heldEmoji == emoji) _stopHold();
        },
        child: GestureDetector(
          onLongPressStart: widget.canSend ? (d) => _startHold(emoji, d) : null,
          onLongPressMoveUpdate: (d) => _moveHold(emoji, d),
          onLongPressEnd: (_) {
            if (_heldEmoji == emoji) _stopHold();
          },
          onLongPressCancel: () {
            if (_heldEmoji == emoji) _stopHold();
          },
          child: IconButton(
            key: ValueKey('spark-send-$emoji'),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 48),
            onPressed: widget.canSend ? () => widget.onSend(emoji) : null,
            icon: Text(
              emoji,
              style: pairzeeEmojiStyle.copyWith(fontSize: 21 + 3 * widget.roomy),
              // Shortcuts remain legible at large system text sizes without
              // exceeding their full-height touch targets.
              textScaler: TextScaler.noScaling,
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final sparks = [...kEmojiBursts, ..._custom];
    return DecoratedBox(
      key: const ValueKey('spark-glass-pill'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(c.cross.withValues(alpha: c.isDark ? .10 : .075), c.glassSolid),
            c.glassSolid,
            Color.alphaBlend(c.cross.withValues(alpha: c.isDark ? .045 : .04), c.glassSolid),
          ],
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: EdgeInsets.fromLTRB(6, 2 + widget.roomy, 6, 5 + 3 * widget.roomy),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(children: [
                const SizedBox(width: 8),
                Expanded(child: Semantics(
                  header: true,
                  child: Text('Send a spark', style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: c.ink, fontWeight: FontWeight.w700,
                  )),
                )),
                TextButton(
                  onPressed: _ready && !_saving ? _edit : null,
                  child: const Text('Edit'),
                ),
              ]),
              LayoutBuilder(builder: (context, constraints) {
                // Six default sparks, or seven on a typical portrait phone
                // with one custom shortcut, fill the complete pill evenly.
                // When there are more shortcuts than can safely fit, keep
                // touch targets at least 44×48 and allow horizontal browsing.
                final width = (constraints.maxWidth / sparks.length)
                    .clamp(44.0, double.infinity).toDouble();
                return SingleChildScrollView(
                  key: const ValueKey('spark-row-scroll'),
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final emoji in sparks) _sparkButton(emoji, width: width),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }
}

class _SparkEditor extends StatefulWidget {
  const _SparkEditor({required this.initial});
  final List<String> initial;

  @override
  State<_SparkEditor> createState() => _SparkEditorState();
}

class _SparkEditorState extends State<_SparkEditor> {
  static const _suggestions = ['✨', '🫶', '💜', '🥹', '🌙', '💯', '🙌', '🌻'];
  late List<String> _custom = List.of(widget.initial);
  final _entry = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  void _add(String raw) {
    final emoji = SparkPreferences.parse(raw.trim());
    if (emoji == null) {
      setState(() => _error = 'Enter one emoji.');
      return;
    }
    if (_custom.length >= SparkPreferences.maxCustom) {
      setState(() => _error = 'Remove a custom spark before adding another.');
      return;
    }
    final next = SparkPreferences.shortcuts([..._custom, emoji]);
    if (next.length == _custom.length) {
      setState(() => _error = 'That spark is already available.');
      return;
    }
    setState(() {
      _custom = next;
      _error = null;
    });
    _entry.clear();
  }

  void _save() {
    if (_entry.text.trim().isNotEmpty) {
      final before = _custom.length;
      _add(_entry.text);
      if (_custom.length == before) return;
    }
    Navigator.pop(context, _custom);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Edit your sparks', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 6),
            const Text('Add up to 6 shortcuts. The original sparks stay available.'),
            const SizedBox(height: 16),
            if (_custom.isNotEmpty) ...[
              Wrap(spacing: 8, runSpacing: 4, children: [
                for (final emoji in _custom)
                  InputChip(
                    label: Text(emoji, style: pairzeeEmojiStyle),
                    deleteButtonTooltipMessage: 'Remove $emoji',
                    onDeleted: () => setState(() {
                      _custom = _custom.where((e) => e != emoji).toList();
                      _error = null;
                    }),
                  ),
              ]),
              const SizedBox(height: 12),
            ],
            TextField(
              key: const ValueKey('custom-spark-input'),
              controller: _entry,
              maxLength: 8,
              decoration: InputDecoration(
                labelText: 'Type or paste an emoji',
                counterText: '',
                errorText: _error,
                suffixIcon: IconButton(
                  tooltip: 'Add spark',
                  onPressed: () => _add(_entry.text),
                  icon: const Icon(Icons.add_rounded),
                ),
              ),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: _add,
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final emoji in _suggestions)
                Tooltip(
                  message: 'Add $emoji',
                  child: ActionChip(label: Text(emoji, style: pairzeeEmojiStyle), onPressed: () => _add(emoji)),
                ),
            ]),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(onPressed: _save, child: const Text('Save sparks')),
            ),
          ],
        ),
      ),
    ),
  );
}
