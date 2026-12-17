import 'package:flutter/material.dart';

/// The only content visible when Android floats an accepted Pairzee call.
/// Use one active remote renderer or a generic call tile; never paint chat,
/// navigation, or self-view behind the PiP surface.
class CallPictureInPicture extends StatelessWidget {
  const CallPictureInPicture({
    super.key,
    required this.video,
    required this.reconnecting,
    this.preview,
    this.onHold = false,
  });

  final bool video;
  final bool reconnecting;
  final Widget? preview;
  final bool onHold;

  @override
  Widget build(BuildContext context) {
    final label = video ? 'Video call' : 'Voice call';
    final feed = video && !onHold ? preview : null;
    final status = onHold ? 'On hold' : reconnecting ? 'Reconnecting…' : label;
    return Semantics(
      label: status,
      child: ColoredBox(
        color: const Color(0xFF211B30),
        child: LayoutBuilder(
          builder: (_, size) {
            final unit = (size.biggest.shortestSide / 110).clamp(.45, 2).toDouble();
            if (feed != null) {
              return Stack(
                fit: StackFit.expand,
                children: [
                  feed,
                  if (reconnecting)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        color: Colors.black87,
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                        child: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Reconnecting…',
                              style: TextStyle(color: Colors.white)),
                        ),
                      ),
                    ),
                ],
              );
            }
            return Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      video ? Icons.videocam_rounded : Icons.call_rounded,
                      color: const Color(0xFFFAD1E9),
                      size: 30 * unit,
                    ),
                    SizedBox(height: 6 * unit),
                    Text(
                      status,
                      style: TextStyle(color: Colors.white, fontSize: 13 * unit),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
