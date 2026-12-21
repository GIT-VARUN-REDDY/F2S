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
  });

  final VoidCallback? onPlayPause;
  final bool playing;
  final VoidCallback? onBack;
  final VoidCallback? onForward;
  final VoidCallback? onMaximize;
  final Widget timeline;

  static const _targetSize = 48.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        // Keep Play as close to the physical center as the compact frame allows,
        // without overlapping the separate bottom control targets.
        final bottom = (_targetSize * 3 + 2 - box.maxHeight)
            .clamp(0.0, _targetSize)
            .toDouble();
        return Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(
                child: ColoredBox(color: Colors.black.withValues(alpha: .56))),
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
                      'Expand preview', Icons.fullscreen_rounded, onMaximize),
                ],
              ),
            ),
          ],
        );
      });

  Widget _action(
    String tooltip,
    IconData icon,
    VoidCallback? onPressed, {
    double iconSize = 24,
  }) =>
      IconButton(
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
