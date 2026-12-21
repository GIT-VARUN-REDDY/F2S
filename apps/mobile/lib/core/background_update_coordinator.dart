import 'dart:async';

import 'package:flutter/widgets.dart';

typedef BeginUpdateDownload = Future<Map<String, dynamic>> Function(
  String version,
  String url,
  int? expectedBytes,
);

/// A single app-wide presenter for Android's persistent download job.
class BackgroundUpdateCoordinator extends ChangeNotifier {
  BackgroundUpdateCoordinator({
    required BeginUpdateDownload begin,
    required Future<Map<String, dynamic>> Function() read,
    required Future<String> Function(bool explicit) launch,
    required Future<void> Function() openPermissionSettings,
    this.pollInterval = const Duration(seconds: 2),
  })  : _begin = begin,
        _read = read,
        _launch = launch,
        _openPermissionSettings = openPermissionSettings;

  final BeginUpdateDownload _begin;
  final Future<Map<String, dynamic>> Function() _read;
  final Future<String> Function(bool) _launch;
  final Future<void> Function() _openPermissionSettings;
  final Duration pollInterval;

  Map<String, dynamic> _state = const {};
  String? get version => _state['version'] as String?;
  String get state => _state['state'] as String? ?? 'idle';
  String? get detail => _state['detail'] as String?;
  bool get transferring => state == 'running' || state == 'paused';
  int? get received => (_state['received'] as num?)?.toInt();
  double? get progress {
    final downloaded = received;
    final total = _state['total'];
    return downloaded != null && total is num && total > 0
        ? (downloaded / total).clamp(0.0, transferring ? .99 : 1.0)
        : null;
  }

  String get statusText => switch (state) {
        'ready' || 'offered' => 'Ready to install',
        'failed' => switch (detail) {
            'storage' => 'Not enough space for the update.',
            'resume' => 'Couldn’t resume the download. Try again.',
            'missing' => 'The downloaded file is missing. Try again.',
            _ => 'Download failed. Try again.',
          },
        'paused' => switch (detail) {
            'wifi' => 'Waiting for Wi-Fi',
            'network' => 'Waiting for a connection',
            _ => 'Waiting to retry',
          },
        _ =>
          detail == 'connecting' || starting ? 'Connecting…' : 'Downloading…',
      };

  String? get progressText {
    final percentage = progress;
    if (percentage != null) return '${(percentage * 100).floor()}%';
    final bytes = received;
    if (bytes != null && bytes > 0) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB downloaded';
    }
    return null;
  }

  String? error;
  bool starting = false;
  bool needsPermission = false;
  bool _busy = false;
  bool _refreshPending = false;
  bool _explicitPending = false;
  int _generation = 0;
  bool _disposed = false;
  bool _active = false;
  bool _returningFromSettings = false;
  AppLifecycleListener? _lifecycle;
  Timer? _poll;

  void monitor() {
    if (_lifecycle != null || _disposed) return;
    _active = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _active = true;
        needsPermission = false;
        final retry = _returningFromSettings;
        _returningFromSettings = false;
        unawaited(refresh(explicit: retry));
      },
      onInactive: _pause,
      onHide: _pause,
      onPause: _pause,
    );
    unawaited(refresh());
  }

  void _pause() {
    _active = false;
    _poll?.cancel();
    _poll = null;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _plan() {
    _poll?.cancel();
    _poll = null;
    if (_disposed || !_active) return;
    if (transferring || state == 'ready' && !needsPermission) {
      _poll = Timer(pollInterval, () => unawaited(refresh()));
    }
  }

  Future<void> start(String version, String url, {int? expectedBytes}) async {
    if (_disposed || starting) return;
    monitor();
    starting = true;
    _generation++;
    error = null;
    _notify();
    try {
      final next = await _begin(version, url, expectedBytes);
      if (_disposed) return;
      _state = next;
      needsPermission = false;
    } catch (_) {
      error = 'Could not start the update download. Try again.';
    } finally {
      starting = false;
      _finishRefresh();
    }
  }

  void _finishRefresh() {
    _notify();
    if (_active && _refreshPending && !_disposed) {
      final explicit = _explicitPending;
      _refreshPending = _explicitPending = false;
      unawaited(refresh(explicit: explicit));
    } else {
      _plan();
    }
  }

  Future<void> refresh({bool explicit = false}) async {
    if (_disposed || !_active) return;
    if (_busy || starting) {
      _refreshPending = true;
      _explicitPending = _explicitPending || explicit;
      return;
    }
    _busy = true;
    final generation = _generation;
    try {
      final next = await _read().timeout(const Duration(seconds: 8));
      if (_disposed || !_active || generation != _generation) return;
      _state = next;
      error = null;
      if (state == 'ready' || explicit && state == 'offered') {
        final result = await _launch(explicit);
        if (_disposed || generation != _generation) return;
        if (result == 'offered') {
          _state = {..._state, 'state': 'offered'};
          error = null;
        } else if (result == 'needsPermission') {
          needsPermission = true;
          if (explicit && _active) {
            _returningFromSettings = true;
            await _openPermissionSettings();
          }
        } else if (result == 'upToDate') {
          _state = const {};
          error = null;
        } else if (result == 'rejected') {
          _state = {..._state, 'state': 'failed'};
          error = 'This download did not pass the Pairzee installer check.';
        }
      }
      if (state == 'failed') {
        error ??= statusText;
      }
    } catch (_) {
      if (explicit || state == 'ready') {
        error = 'Could not open Android’s installer. Try again.';
        // Keep a completed file for explicit retry instead of looping.
        if (state == 'ready') {
          _state = {..._state, 'state': 'offered'};
        }
      }
    } finally {
      _busy = false;
      if (state == 'offered') _explicitPending = false;
      _finishRefresh();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _poll?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }
}
