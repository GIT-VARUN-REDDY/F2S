import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// A deliberate swipe toward the trailing edge replies; vertical scroll stays
/// with the enclosing history, and a long press still opens message actions.
class ChatMessageGestures extends StatefulWidget {
  const ChatMessageGestures({
    super.key,
    required this.onReply,
    required this.onLongPress,
    required this.child,
  });

  final VoidCallback onReply;
  final VoidCallback onLongPress;
  final Widget child;

  @override
  State<ChatMessageGestures> createState() => _ChatMessageGesturesState();
}

class _ChatMessageGesturesState extends State<ChatMessageGestures> {
  static const _threshold = 46.0;
  static const _travel = 56.0;
  double _drag = 0;

  void _reset() {
    if (_drag != 0) setState(() => _drag = 0);
  }

  @override
  Widget build(BuildContext context) {
    final sign = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: widget.onLongPress,
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragUpdate: (details) {
        final next = (_drag + sign * details.delta.dx).clamp(0.0, _travel).toDouble();
        if (next != _drag) setState(() => _drag = next);
      },
      onHorizontalDragEnd: (_) {
        final reply = _drag >= _threshold;
        _reset();
        if (reply) widget.onReply();
      },
      onHorizontalDragCancel: _reset,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (_drag > 0)
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Opacity(
                      opacity: (_drag / _threshold).clamp(0.0, 1.0).toDouble(),
                      child: Icon(
                        Icons.reply_rounded,
                        color: Theme.of(context).colorScheme.onSurface,
                        size: 22,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Transform.translate(
            offset: Offset(sign * _drag, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

class ChatMessageMeta extends StatelessWidget {
  const ChatMessageMeta({
    super.key,
    required this.createdAt,
    required this.mine,
    required this.seen,
    required this.color,
  });

  final String createdAt;
  final bool mine;
  final bool seen;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final timestamp = DateTime.tryParse(createdAt)?.toLocal();
    final localizations = MaterialLocalizations.of(context);
    final time = timestamp == null
        ? null
        : localizations.formatTimeOfDay(
            TimeOfDay.fromDateTime(timestamp),
            alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
          );
    if (time == null && !mine) return const SizedBox.shrink();
    final style = TextStyle(color: color, fontSize: 11, height: 1.25);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 7,
        runSpacing: 3,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (time != null)
            Tooltip(
              message: localizations.formatFullDate(timestamp!),
              child: Text(time, style: style),
            ),
          if (mine)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: Icon(seen ? Icons.done_all_rounded : Icons.done_rounded,
                      size: 13, color: color),
                ),
                const SizedBox(width: 3),
                Text(seen ? 'Seen' : 'Sent', style: style),
              ],
            ),
        ],
      ),
    );
  }
}
