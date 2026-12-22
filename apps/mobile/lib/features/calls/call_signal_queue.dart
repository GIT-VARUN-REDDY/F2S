import 'dart:async';
import 'dart:collection';

/// Holds signaling until the native peer connection and local tracks are ready.
/// Each call owns its own queue; closing it drops messages from that attempt.
class CallSignalQueue {
  CallSignalQueue({required this.onError});

  final void Function(Object error, StackTrace stack) onError;
  final _pending = Queue<Map<String, dynamic>>();
  Future<void> Function(Map<String, dynamic>)? _apply;
  bool _closed = false;
  Future<void>? _draining;

  Future<void> get idle => _draining ?? Future.value();

  void add(Map<String, dynamic> signal) {
    if (_closed) return;
    if (_pending.length >= 128) {
      close();
      onError(StateError('Too many queued call signals'), StackTrace.current);
      return;
    }
    _pending.add(signal);
    _flush();
  }

  void ready(Future<void> Function(Map<String, dynamic>) apply) {
    if (_closed) return;
    _apply = apply;
    _flush();
  }

  void _flush() {
    if (_closed || _apply == null || _pending.isEmpty || _draining != null) {
      return;
    }
    _draining = Future<void>.microtask(() async {
      while (!_closed && _pending.isNotEmpty) {
        try {
          await _apply!(_pending.removeFirst());
        } catch (error, stack) {
          close();
          onError(error, stack);
        }
      }
    }).whenComplete(() {
      _draining = null;
      _flush();
    });
  }

  void close() {
    _closed = true;
    _pending.clear();
  }
}
