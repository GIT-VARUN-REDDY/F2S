import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../theme/pairzee_theme.dart';

/// The whole track previews the intended direction. Only release near an end
/// commits; dragging back, an interrupted gesture or a short swipe resets.
class IncomingCallSlider extends StatefulWidget {
  const IncomingCallSlider({
    super.key,
    required this.onDecline,
    required this.onAccept,
    required this.video,
  });

  final VoidCallback onDecline;
  final VoidCallback? onAccept;
  final bool video;

  @override
  State<IncomingCallSlider> createState() => _IncomingCallSliderState();
}

class _IncomingCallSliderState extends State<IncomingCallSlider> {
  static const _acceptColor = Color(0xFF166148);
  static const _declineColor = Color(0xFF932E4B);
  static const _declineAction = CustomSemanticsAction(label: 'Decline call');
  static const _acceptAction = CustomSemanticsAction(label: 'Accept call');

  double _progress = 0;
  bool _dragging = false, _committed = false, _focused = false;
  bool _released = false;

  void _reset() {
    if (_committed) return;
    setState(() {
      _progress = 0;
      _dragging = false;
    });
  }

  void _commit(bool accept) {
    final action = accept ? widget.onAccept : widget.onDecline;
    if (_committed || action == null) return;
    setState(() {
      _dragging = false;
      _committed = true;
      _progress = accept ? 1 : -1;
    });
    action();
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final strength = (_progress.abs() * 1.45).clamp(0.0, 1.0);
    final tint = _progress < 0 ? _declineColor : _acceptColor;
    final base = c.isDark ? const Color(0xFF29233A) : const Color(0xFFEAE4F9);
    final fill = Color.lerp(base, tint, strength)!;
    final textInk = c.foregroundOn(fill);
    final duration = _dragging || MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 190);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 350),
      child: Semantics(
        container: true,
        label: 'Incoming call actions',
        hint: widget.onAccept == null
            ? 'Slide left to decline'
            : 'Slide left to decline or right to accept',
        customSemanticsActions: _committed
            ? const {}
            : {
                _declineAction: () => _commit(false),
                if (widget.onAccept != null) _acceptAction: () => _commit(true),
              },
        child: FocusableActionDetector(
          onShowFocusHighlight: (value) => setState(() => _focused = value),
          shortcuts: {
            const SingleActivator(LogicalKeyboardKey.arrowLeft):
                const _CallDirection(false),
            if (widget.onAccept != null)
              const SingleActivator(LogicalKeyboardKey.arrowRight):
                  const _CallDirection(true),
          },
          actions: {
            _CallDirection: CallbackAction<_CallDirection>(
              onInvoke: (intent) => _commit(intent.accept),
            ),
          },
          child: ExcludeSemantics(
            child: AnimatedContainer(
              key: const ValueKey('incoming-call-track'),
              duration: duration,
              curve: Curves.easeOutCubic,
              height: 62,
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(999),
                border: _focused ? Border.all(color: c.cross, width: 2) : null,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: LayoutBuilder(
                  builder: (context, box) {
                    const size = 48.0;
                    final travel = (box.maxWidth - size) / 2;
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        if (_progress.abs() >= .35)
                          Center(
                            child: Text(
                              _progress < 0 ? 'Decline' : 'Accept',
                              style: TextStyle(
                                color: textInk,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          )
                        else
                          Positioned.fill(
                            child: Row(
                              textDirection: TextDirection.ltr,
                              children: [
                                Expanded(
                                  child: _DirectionLabel(
                                    text: 'Decline',
                                    left: true,
                                    color: textInk,
                                    visible: _progress > -.35,
                                  ),
                                ),
                                const SizedBox(width: size),
                                Expanded(
                                  child: _DirectionLabel(
                                    text: 'Accept',
                                    left: false,
                                    color: textInk,
                                    visible:
                                        widget.onAccept != null &&
                                        _progress < .35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        AnimatedPositioned(
                          duration: duration,
                          curve: Curves.easeOutCubic,
                          left: travel * (1 + _progress),
                          child: Listener(
                            onPointerDown: (_) => _released = false,
                            onPointerUp: (_) => _released = true,
                            onPointerCancel: (_) {
                              _released = false;
                              _reset();
                            },
                            child: GestureDetector(
                              key: const ValueKey('incoming-call-handle'),
                              behavior: HitTestBehavior.opaque,
                              dragStartBehavior: DragStartBehavior.down,
                              onHorizontalDragStart: _committed
                                  ? null
                                  : (_) {
                                      setState(() => _dragging = true);
                                    },
                              onHorizontalDragUpdate: _committed
                                  ? null
                                  : (event) {
                                      if (travel <= 0) return;
                                      setState(
                                        () => _progress =
                                            (_progress +
                                                    event.delta.dx / travel)
                                                .clamp(
                                                  -1.0,
                                                  widget.onAccept == null
                                                      ? 0.0
                                                      : 1.0,
                                                ),
                                      );
                                    },
                              onHorizontalDragCancel: _reset,
                              onHorizontalDragEnd: _committed
                                  ? null
                                  : (_) {
                                      if (!_released) {
                                        _reset();
                                      } else if (_progress <= -.82) {
                                        _commit(false);
                                      } else if (_progress >= .82) {
                                        _commit(true);
                                      } else {
                                        _reset();
                                      }
                                    },
                              child: Container(
                                width: size,
                                height: size,
                                decoration: BoxDecoration(
                                  gradient: c.brandGrad,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  _progress < -.35
                                      ? Icons.call_end_rounded
                                      : widget.video
                                      ? Icons.videocam_rounded
                                      : Icons.call_rounded,
                                  color: c.onAccent,
                                  size: 22,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CallDirection extends Intent {
  const _CallDirection(this.accept);
  final bool accept;
}

class _DirectionLabel extends StatelessWidget {
  const _DirectionLabel({
    required this.text,
    required this.left,
    required this.color,
    required this.visible,
  });

  final String text;
  final bool left, visible;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox.shrink();
    final arrow = Icon(
      left ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
      size: 17,
      color: color,
    );
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            textDirection: TextDirection.ltr,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (left) arrow,
              Text(
                text,
                style: TextStyle(
                  color: color,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (!left) arrow,
            ],
          ),
        ),
      ),
    );
  }
}
