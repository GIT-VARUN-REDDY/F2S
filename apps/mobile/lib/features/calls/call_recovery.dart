import 'dart:async';

/// Retries signaling for one uninterrupted outage. A new outage can recover
/// again; retries never overlap or survive cancellation or hangup.
class CallRecovery {
  CallRecovery({
    this.grace = const Duration(seconds: 2),
    this.interval = const Duration(seconds: 3),
    this.deadline = const Duration(seconds: 40),
  });

  final Duration grace, interval, deadline;
  Timer? _next, _timeout;
  int _generation = 0;
  bool get active => _timeout != null;

  void start({
    required Future<void> Function(bool Function() current) attempt,
    required void Function() expired,
  }) {
    if (active) return;
    final generation = ++_generation;
    bool current() => active && _generation == generation;
    _timeout = Timer(deadline, () {
      if (!current()) return;
      stop();
      expired();
    });
    Future<void> tick() async {
      if (!current()) return;
      try {
        await attempt(current);
      } catch (_) {
        // A network change can interrupt even the current local operation.
        // Let the next attempt retry within the same bounded window.
      }
      if (current()) _next = Timer(interval, () => unawaited(tick()));
    }
    _next = Timer(grace, () => unawaited(tick()));
  }

  void stop() {
    _generation++;
    _next?.cancel();
    _timeout?.cancel();
    _next = _timeout = null;
  }
}
