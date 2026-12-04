/// Coordinates Firebase startup and registration without letting an early
/// signed-in session check skip registration while permissions are pending.
class PushRegistration {
  PushRegistration({
    required this.initialize,
    required this.hasSession,
    required this.loadToken,
    required this.register,
  });

  final Future<bool> Function() initialize;
  final bool Function() hasSession;
  final Future<String?> Function() loadToken;
  final Future<void> Function(String) register;

  Future<bool>? _initializing;
  Future<void>? _syncing;
  String? _token;
  String? _syncScope;

  String? get token => _token;

  Future<bool> ready() => _initializing ??= _initialize();

  Future<bool> _initialize() async {
    try {
      if (await initialize()) return true;
      _initializing = null;
      return false;
    } catch (_) {
      _initializing = null;
      rethrow;
    }
  }

  Future<void> sync({bool Function()? stillCurrent, String? scope}) {
    final pending = _syncing;
    if (pending != null) {
      if (_syncScope == scope) return pending;
      // A lagging registration for another session must not swallow this one.
      return pending.then(
        (_) => sync(stillCurrent: stillCurrent, scope: scope),
        onError: (Object _) => sync(stillCurrent: stillCurrent, scope: scope),
      );
    }
    _syncScope = scope;
    return _syncing = _sync(stillCurrent).whenComplete(() => _syncing = null);
  }

  Future<void> _sync(bool Function()? stillCurrent) async {
    bool active() => hasSession() && (stillCurrent?.call() ?? true);
    if (!active() || !await ready() || !active()) return;

    // A token refresh may arrive while getToken is in flight.
    if (_token == null) {
      final loaded = await loadToken();
      _token ??= loaded;
    }
    if (!active() || _token == null || _token!.isEmpty) return;
    await register(_token!);
  }

  /// Refresh tokens use the same serialized registration path. If a
  /// registration is already running, replay with the latest token afterward.
  Future<void> refresh(String token) async {
    _token = token;
    final pending = _syncing;
    if (pending != null) {
      try {
        await pending;
      } catch (_) {
        // Retry the refreshed token even when the previous POST failed.
      }
    }
    await sync();
  }
}
