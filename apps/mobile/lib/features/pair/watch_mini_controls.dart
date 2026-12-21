import 'dart:async';

import 'package:flutter/material.dart';

/// The controls for a thumbnail preview, never for a live YouTube iframe.
class WatchMiniControls extends StatelessWidget {
  const WatchMiniControls({
    super.key,
    required this.onPlayPause,
    required this.playing,
    required this.onBack,
    required this.onForward,
    required this.onMaximize,
    required this.timeline,
    this.expanded = false,
    this.maximizeTooltip = 'Expand preview',
  });

  final VoidCallback? onPlayPause;
  final bool playing;
  final VoidCallback? onBack;
  final VoidCallback? onForward;
  final VoidCallback? onMaximize;
  final Widget timeline;
  final bool expanded;
  final String maximizeTooltip;

  static const _targetSize = 48.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // Keep Play as close to the physical center as the compact frame allows,
      // without overlapping the separate bottom control targets.
      final bottom = (_targetSize * 3 + 2 - box.maxHeight)
          .clamp(0.0, _targetSize)
          .toDouble();
      return Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: ColoredBox(color: Colors.black.withValues(alpha: .56)),
          ),
          Padding(
            padding: EdgeInsets.only(bottom: bottom),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _action('Back 10 seconds', Icons.replay_10_rounded, onBack),
                  _action(
                    playing ? 'Pause video' : 'Play video',
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    onPlayPause,
                    iconSize: 32,
                  ),
                  _action(
                    'Forward 10 seconds',
                    Icons.forward_10_rounded,
                    onForward,
                  ),
                ],
              ),
            ),
          ),
          PositionedDirectional(
            bottom: 0,
            start: 8,
            end: 0,
            height: _targetSize,
            child: Row(
              children: [
                Expanded(child: timeline),
                _action(
                  maximizeTooltip,
                  expanded
                      ? Icons.fullscreen_exit_rounded
                      : Icons.fullscreen_rounded,
                  onMaximize,
                ),
              ],
            ),
          ),
        ],
      );
    },
  );

  Widget _action(
    String tooltip,
    IconData icon,
    VoidCallback? onPressed, {
    double iconSize = 24,
  }) => IconButton(
    tooltip: tooltip,
    icon: Icon(icon),
    iconSize: iconSize,
    color: Colors.white,
    disabledColor: Colors.white54,
    constraints: const BoxConstraints.tightFor(
      width: _targetSize,
      height: _targetSize,
    ),
    padding: EdgeInsets.zero,
    onPressed: onPressed,
  );
}

/// Shows Pairzee's controls only on artwork, not on an embedded player.
class WatchTapControls extends StatefulWidget {
  const WatchTapControls({
    super.key,
    required this.artwork,
    required this.controls,
  });

  final Widget artwork;
  final Widget controls;

  @override
  State<WatchTapControls> createState() => _WatchTapControlsState();
}

class _WatchTapControlsState extends State<WatchTapControls> {
  Timer? _idle;
  bool _visible = false;

  void _restart() {
    _idle?.cancel();
    _idle = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _visible = false);
    });
  }

  @override
  void dispose() {
    _idle?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () {
      setState(() => _visible = true);
      _restart();
    },
    child: Stack(
      fit: StackFit.expand,
      children: [
        widget.artwork,
        IgnorePointer(
          ignoring: !_visible,
          child: ExcludeSemantics(
            excluding: !_visible,
            child: AnimatedOpacity(
              opacity: _visible ? 1 : 0,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 170),
              child: Listener(
                onPointerDown: (_) => _idle?.cancel(),
                onPointerUp: (_) => _restart(),
                onPointerCancel: (_) => _restart(),
                child: widget.controls,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
