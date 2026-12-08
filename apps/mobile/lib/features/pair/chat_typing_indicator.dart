import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A short-lived signal, not a durable presence or a message.
class ChatTypingActivity {
  ChatTypingActivity({required this.send, required this.onPartnerChanged});

  final void Function(bool) send;
  final void Function(bool) onPartnerChanged;
  Timer? _idle;
  Timer? _stale;
  DateTime? _lastSent;
  bool _local = false;
  bool _partner = false;

  void textChanged(String value) {
    if (value.trim().isEmpty) {
      stopLocal();
      return;
    }
    final now = DateTime.now();
    if (!_local ||
        _lastSent == null ||
        now.difference(_lastSent!) >= const Duration(milliseconds: 900)) {
      _local = true;
      _lastSent = now;
      send(true);
    }
    _idle?.cancel();
    _idle = Timer(const Duration(seconds: 2), stopLocal);
  }

  void stopLocal() {
    _idle?.cancel();
    if (!_local) return;
    _local = false;
    _lastSent = null;
    send(false);
  }

  void receive(bool typing) {
    _stale?.cancel();
    if (typing) {
      _stale = Timer(const Duration(seconds: 4), () => receive(false));
    }
    if (_partner == typing) return;
    _partner = typing;
    onPartnerChanged(typing);
  }

  void reset() {
    stopLocal();
    receive(false);
  }

  void dispose() {
    stopLocal();
    _stale?.cancel();
  }
}

class ChatTypingIndicator extends StatefulWidget {
  const ChatTypingIndicator({super.key, required this.color});
  final Color color;

  @override
  State<ChatTypingIndicator> createState() => _ChatTypingIndicatorState();
}

class _ChatTypingIndicatorState extends State<ChatTypingIndicator>
    with SingleTickerProviderStateMixin {
  late final _beat = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1050),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _beat.stop();
      _beat.value = 0;
    } else if (!_beat.isAnimating) {
      _beat.repeat();
    }
  }

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Partner is typing',
      liveRegion: true,
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Typing', style: TextStyle(fontSize: 12, color: widget.color)),
            const SizedBox(width: 4),
            for (var i = 0; i < 3; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1.4),
                child: AnimatedBuilder(
                  animation: _beat,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: widget.color,
                      shape: BoxShape.circle,
                    ),
                    child: const SizedBox(width: 3.2, height: 3.2),
                  ),
                  builder: (_, child) => Transform.translate(
                    offset: Offset(
                      0,
                      !_beat.isAnimating
                          ? 0
                          : -2 *
                                math.max(
                                  0,
                                  math.sin(2 * math.pi * _beat.value - i * 0.8),
                                ),
                    ),
                    child: child,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
