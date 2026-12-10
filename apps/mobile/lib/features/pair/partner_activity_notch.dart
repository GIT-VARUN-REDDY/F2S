import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/app_state.dart';
import '../../theme/pairzee_theme.dart';

enum _Activity {
  draw(2, Icons.draw_outlined, 'Your pair is drawing', 'Open Draw'),
  watch(
    3,
    Icons.play_circle_outline_rounded,
    'Your pair is watching YouTube',
    'Open Watch Together',
  );

  const _Activity(this.tab, this.icon, this.title, this.action);
  final int tab;
  final IconData icon;
  final String title;
  final String action;
}

typedef _Scope = (String, String, String);

/// Transient partner presence only. Does not create a notification or store history.
class PartnerActivityNotch extends StatefulWidget {
  const PartnerActivityNotch({
    super.key,
    required this.appState,
    required this.obscured,
    this.events,
  });

  final AppState appState;
  final ValueListenable<bool> obscured;
  final Stream<Map<String, dynamic>>? events;

  @override
  State<PartnerActivityNotch> createState() => _PartnerActivityNotchState();
}

class _PartnerActivityNotchState extends State<PartnerActivityNotch>
    with WidgetsBindingObserver {
  final _active = <(_Activity, String), Timer>{};
  StreamSubscription<Map<String, dynamic>>? _events;
  _Scope? _scope;
  int? _openTab;
  bool _foreground = true;

  _Scope? get _currentScope {
    final a = widget.appState;
    final user = a.user;
    final pair = a.pair;
    if (!_foreground ||
        !a.socketConnected ||
        user == null ||
        pair == null ||
        user.pairId != pair.id ||
        pair.id.isEmpty ||
        pair.partner.id.isEmpty) {
      return null;
    }
    return (user.id, pair.id, pair.partner.id);
  }

  _Activity? get _visible {
    if (_scope == null) return null;
    // Drawing takes precedence over a video still playing in the dock.
    for (final kind in _Activity.values) {
      if (_openTab != kind.tab && _active.keys.any((key) => key.$1 == kind)) {
        return kind;
      }
    }
    return null;
  }

  void _clear() {
    for (final timer in _active.values) {
      timer.cancel();
    }
    _active.clear();
  }

  void _onAppChanged() {
    final scope = _currentScope;
    final app = widget.appState;
    final openTab = app.activeTab == 1 ? app.pairSubTab : null;
    if (scope == _scope && openTab == _openTab) return;
    setState(() {
      if (scope != _scope) _clear();
      _scope = scope;
      _openTab = openTab;
    });
  }

  void _onEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    _onAppChanged();
    final scope = _scope;
    if (scope == null ||
        event['pairId'] != scope.$2 ||
        event['from'] != scope.$3) {
      return;
    }
    final kind = switch (event['kind']) {
      'draw' => _Activity.draw,
      'watch' => _Activity.watch,
      _ => null,
    };
    final source = event['source'];
    final active = event['active'];
    if (kind == null ||
        source is! String ||
        source.isEmpty ||
        source.length > 40 ||
        active is! bool) {
      return;
    }
    final key = (kind, source);
    final before = _visible;
    _active.remove(key)?.cancel();
    if (active) {
      if (_active.length >= 16) _active.remove(_active.keys.first)?.cancel();
      _active[key] = Timer(
        Duration(seconds: kind == _Activity.draw ? 4 : 12),
        () {
          final old = _visible;
          _active.remove(key);
          if (mounted && old != _visible) setState(() {});
        },
      );
    }
    // A heartbeat renews the lifetime without reanimating or rebuilding.
    if (before != _visible) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    widget.appState.addListener(_onAppChanged);
    _events = (widget.events ?? widget.appState.onPairActivity).listen(
      _onEvent,
    );
    _scope = _currentScope;
    _openTab =
        widget.appState.activeTab == 1 ? widget.appState.pairSubTab : null;
  }

  @override
  void didUpdateWidget(covariant PartnerActivityNotch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appState != widget.appState ||
        oldWidget.events != widget.events) {
      oldWidget.appState.removeListener(_onAppChanged);
      widget.appState.addListener(_onAppChanged);
      _events?.cancel();
      _clear();
      _events = (widget.events ?? widget.appState.onPairActivity).listen(
        _onEvent,
      );
      _onAppChanged();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _onAppChanged();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.appState.removeListener(_onAppChanged);
    _events?.cancel();
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: widget.obscured,
        builder: (context, obscured, _) {
          if (obscured || MediaQuery.viewInsetsOf(context).bottom > 0) {
            return const SizedBox.shrink();
          }
          final kind = _visible;
          final pairId = _scope?.$2;
          final reduced = MediaQuery.disableAnimationsOf(context);
          return Align(
            alignment: Alignment.topCenter,
            child: AnimatedSwitcher(
              key: ValueKey(_scope),
              duration:
                  reduced ? Duration.zero : const Duration(milliseconds: 290),
              reverseDuration:
                  reduced ? Duration.zero : const Duration(milliseconds: 190),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              layoutBuilder: (current, past) => Stack(
                alignment: Alignment.topCenter,
                children: [
                  for (final child in past)
                    IgnorePointer(child: ExcludeSemantics(child: child)),
                  if (current != null) current,
                ],
              ),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween(
                    begin: const Offset(0, -.45),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: kind == null || pairId == null
                  ? null
                  : _Pill(
                      key: ValueKey((pairId, kind)),
                      kind: kind,
                      onTap: () {
                        if (_currentScope?.$2 == pairId &&
                            _visible == kind &&
                            !widget.obscured.value) {
                          widget.appState.openPairActivity(pairId, kind.tab);
                        }
                      },
                    ),
            ),
          );
        },
      );
}

class _Pill extends StatelessWidget {
  const _Pill({super.key, required this.kind, required this.onTap});

  final _Activity kind;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = PairzeeColors.of(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(25),
    );
    final accent =
        colors.isDark ? const Color(0xFFF8AFDE) : const Color(0xFF6D2D60);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 306),
      child: Semantics(
        button: true,
        onTap: onTap,
        liveRegion: true,
        label: '${kind.title}. Live. ${kind.action}',
        child: Material(
          elevation: colors.isDark ? 4 : 0,
          color:
              colors.isDark ? const Color(0xFF24162B) : const Color(0xFFFFF5FA),
          shadowColor:
              colors.isDark ? const Color(0x55311C49) : Colors.transparent,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            excludeFromSemantics: true,
            onTap: onTap,
            customBorder: shape,
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 6, 11, 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: colors.activePillGrad,
                      ),
                      child: Icon(
                        kind.icon,
                        size: 20,
                        color: colors.activePillInk,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        kind.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.ink,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: .10),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: accent,
                                shape: BoxShape.circle,
                              ),
                              child: const SizedBox.square(dimension: 5),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'LIVE',
                              style: TextStyle(
                                color: accent,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 3),
                    Icon(Icons.chevron_right_rounded, color: accent, size: 16),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
