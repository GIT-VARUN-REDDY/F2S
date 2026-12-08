import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:record/record.dart';

import '../../core/temporary_media.dart';

enum ChatVoicePhase { idle, starting, recording, stopping, ready, uploading }

/// Owns exactly one local recording. A failed upload keeps the draft, not the
/// remote message, for retry. Leaving the chat drops the draft and mic access.
class ChatVoiceRecorder extends ChangeNotifier {
  ChatVoiceRecorder({
    required Future<void> Function(File, double) send,
    required bool Function() canUse,
    AudioRecorder? recorder,
    TemporaryMedia? scratch,
    Duration maxDuration = const Duration(minutes: 4, seconds: 55),
    Duration minDuration = const Duration(milliseconds: 400),
  }) : _send = send,
       _canUse = canUse,
       _recorder = recorder,
       _scratch = scratch ?? TemporaryMedia.shared,
       _maxDuration = maxDuration,
       _minDuration = minDuration;

  final Future<void> Function(File, double) _send;
  final bool Function() _canUse;
  AudioRecorder? _recorder;
  final TemporaryMedia _scratch;
  final Duration _maxDuration;
  final Duration _minDuration;
  final Stopwatch _clock = Stopwatch();
  Future<void>? _operation;
  Timer? _tick;
  File? _draft;
  double _duration = 0;
  bool _closed = false;
  bool _interrupted = false;
  ChatVoicePhase phase = ChatVoicePhase.idle;
  String? error;

  Duration get elapsed => _clock.elapsed;
  bool get hasVoice => phase != ChatVoicePhase.idle;
  bool get _active => !_closed && !_interrupted && _canUse();

  void _publish(ChatVoicePhase next, {String? message}) {
    phase = next;
    error = message;
    if (!_closed) notifyListeners();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_operation != null || _closed) return;
    final pending = Future.microtask(action);
    _operation = pending;
    try {
      await pending;
    } finally {
      _operation = null;
    }
  }

  Future<void> toggle() => _run(() async {
    switch (phase) {
      case ChatVoicePhase.idle:
        await _start();
      case ChatVoicePhase.recording:
        await _stop(send: true);
      case ChatVoicePhase.ready:
        await _upload();
      default:
        return;
    }
  });

  Future<void> _start() async {
    if (!_canUse()) return;
    _interrupted = false;
    _publish(ChatVoicePhase.starting);
    try {
      final recorder = _recorder ??= AudioRecorder();
      if (!await recorder.hasPermission()) {
        _publish(
          ChatVoicePhase.idle,
          message:
              'Allow microphone access in Settings to record a voice note.',
        );
        return;
      }
      if (!_active) return _abandon();
      _draft = await _scratch.create(TemporaryMediaKind.voice);
      if (!_active) return _abandon();
      await recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          sampleRate: 44100,
          bitRate: 64000,
          numChannels: 1,
        ),
        path: _draft!.path,
      );
      if (!_active) return _abandon();
      _clock
        ..reset()
        ..start();
      _publish(ChatVoicePhase.recording);
      _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (elapsed >= _maxDuration) {
          unawaited(_run(() => _stop(send: false)));
        } else if (!_closed) {
          notifyListeners();
        }
      });
    } catch (_) {
      await _abandon(message: 'Couldn’t start recording. Try again.');
    }
  }

  void _stopClock() {
    _tick?.cancel();
    _tick = null;
    _clock.stop();
  }

  Future<void> _stop({required bool send}) async {
    _stopClock();
    _publish(ChatVoicePhase.stopping);
    try {
      final path = await _recorder?.stop();
      final draft = _draft;
      if (!_active) return _abandon();
      if (elapsed < _minDuration) {
        await _dropDraft();
        _publish(
          ChatVoicePhase.idle,
          message: 'Record a little longer and try again.',
        );
        return;
      }
      if (draft == null ||
          path != draft.path ||
          !await draft.exists() ||
          await draft.length() == 0) {
        throw StateError('Empty voice recording');
      }
      _duration = (elapsed.inMilliseconds / 1000).clamp(0.4, 299.0).toDouble();
      _publish(ChatVoicePhase.ready);
      if (send) await _upload();
    } catch (_) {
      await _abandon(message: 'Couldn’t save this recording. Try again.');
    }
  }

  Future<void> _upload() async {
    final draft = _draft;
    if (draft == null || !_active) return _abandon();
    _publish(ChatVoicePhase.uploading);
    try {
      await _send(draft, _duration);
      await _dropDraft();
      _publish(ChatVoicePhase.idle);
    } catch (_) {
      if (!_active) return _abandon();
      _publish(
        ChatVoicePhase.ready,
        message: 'Couldn’t upload the voice note. Tap Retry or discard it.',
      );
    }
  }

  Future<void> discard() => _run(() => _abandon());

  /// Interrupt capture on real backgrounding or pair/account changes, not the
  /// temporary inactive state caused by the Android permission dialog.
  void interrupt() {
    if (phase != ChatVoicePhase.starting &&
        phase != ChatVoicePhase.recording &&
        phase != ChatVoicePhase.stopping) {
      return;
    }
    _interrupted = true;
    if (_operation == null) unawaited(discard());
  }

  Future<void> _abandon({String? message}) async {
    _stopClock();
    try {
      await _recorder?.cancel();
    } catch (_) {
      // The native recorder may have already stopped.
    }
    await _dropDraft();
    _publish(ChatVoicePhase.idle, message: message);
  }

  Future<void> _dropDraft() async {
    final draft = _draft;
    _draft = null;
    if (draft != null) {
      await _scratch.discard(draft, TemporaryMediaKind.voice);
    }
  }

  @override
  void dispose() {
    _closed = true;
    _stopClock();
    unawaited(_close());
    super.dispose();
  }

  Future<void> _close() async {
    try {
      await _operation;
    } catch (_) {
      // The in-flight operation has no UI to report to after closing.
    } finally {
      await _abandon();
      try {
        await _recorder?.dispose();
      } catch (_) {
        // The platform may already have torn down the recorder.
      }
    }
  }
}
