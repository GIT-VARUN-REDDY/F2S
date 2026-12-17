import 'dart:async';

enum ScreenSharePhase { idle, requesting, sharing, stopping }

/// One video sender for the lifetime of one call. The platform adapter owns
/// explicit projection consent and FGS teardown. The session owns sequencing
/// and must never let stale approval attach to a later call.
class ScreenShareSession<Frame> {
  ScreenShareSession({
    required this.capture,
    required this.cancelCapture,
    required this.send,
    required this.release,
    required this.changed,
    required this.failed,
  });

  final Future<Frame> Function(String captureId) capture;
  final Future<void> Function(String captureId) cancelCapture;
  final Future<void> Function(Frame? frame) send;
  final Future<void> Function(Frame frame) release;
  final void Function(ScreenSharePhase phase) changed;
  final void Function() failed;

  static int _lastCaptureId = 0;
  ScreenSharePhase _phase = ScreenSharePhase.idle;
  ScreenSharePhase get phase => _phase;
  bool get isSharing => _phase == ScreenSharePhase.sharing;

  bool _closed = false, _senderTouched = false;
  String? _captureId;
  Frame? _frame;
  Future<void>? _starting, _stopping;

  void _setPhase(ScreenSharePhase value) {
    _phase = value;
    if (!_closed) changed(value);
  }

  Future<void> begin() async {
    if (_closed || _phase != ScreenSharePhase.idle) return;
    final now = DateTime.now().microsecondsSinceEpoch;
    _lastCaptureId = now > _lastCaptureId ? now : _lastCaptureId + 1;
    final id = _lastCaptureId.toString();
    _captureId = id;
    _setPhase(ScreenSharePhase.requesting);
    final pending = _start(id);
    _starting = pending;
    try {
      await pending;
    } finally {
      if (identical(_starting, pending)) _starting = null;
    }
  }

  Future<void> _start(String id) async {
    try {
      final frame = await capture(id);
      if (_closed || _captureId != id) {
        await _bestEffort(() => release(frame));
        return;
      }
      _frame = frame;
      // A failed native replace can still leave the sender modified. Always
      // attempt to restore it on the same live call once replacement begins.
      _senderTouched = true;
      await send(frame);
      if (!_closed && _captureId == id) {
        _setPhase(ScreenSharePhase.sharing);
      }
    } catch (_) {
      if (!_closed && _captureId == id) {
        // Do not await a stop that must itself await this pending operation.
        scheduleMicrotask(() async {
          if (_closed || _captureId != id) return;
          await end();
          if (!_closed) failed();
        });
      }
    }
  }

  Future<void> platformEnded(String? captureId) async {
    if (captureId == null || captureId != _captureId) return;
    await end();
  }

  Future<void> end({bool restoreCamera = true}) {
    final pending = _stopping;
    if (pending != null) return pending;
    final id = _captureId;
    if (id == null) return Future.value();
    _captureId = null;
    _setPhase(ScreenSharePhase.stopping);
    final work = _stop(id, restoreCamera);
    _stopping = work;
    return work.whenComplete(() {
      if (identical(_stopping, work)) _stopping = null;
      _setPhase(ScreenSharePhase.idle);
    });
  }

  Future<void> _stop(String id, bool restoreCamera) async {
    // Cancellation is issued immediately, not after the Android permission
    // dialog returns or the peer sender finishes replacing its track.
    final cancelled = _bestEffort(() => cancelCapture(id));
    final frame = _frame;
    _frame = null;
    final released = frame == null
        ? Future<void>.value()
        : _bestEffort(() => release(frame));
    await _starting;
    await Future.wait([cancelled, released]);
    final shouldRestore = _senderTouched;
    _senderTouched = false;
    if (shouldRestore && restoreCamera && !_closed) {
      await _bestEffort(() => send(null));
    }
  }

  Future<void> close() {
    _closed = true;
    return end(restoreCamera: false);
  }

  Future<void> _bestEffort(Future<void> Function() work) async {
    try {
      await work();
    } catch (_) {
      // One failed cleanup must not prevent the other release operations.
    }
  }
}
