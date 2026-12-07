import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AndroidCallAction {
  const AndroidCallAction(
    this.callId,
    this.answer,
    this.expiresAt,
    this.accountId,
    this.pairId,
  );
  final String callId;
  final bool answer;
  final DateTime expiresAt;
  final String accountId;
  final String pairId;

  static AndroidCallAction? parse(Map<dynamic, dynamic>? fields) {
    if (fields == null) return null;
    final id = fields['callId'];
    final verb = fields['verb'];
    final expiry = fields['expiresAt'];
    final account = fields['accountId'];
    final pair = fields['pairId'];
    if (id is! String ||
        !RegExp(
          r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
        ).hasMatch(id) ||
        (verb != 'answer' && verb != 'decline') ||
        expiry is! int ||
        expiry < 1 ||
        expiry > 8640000000000000 ||
        account is! String ||
        account.isEmpty ||
        pair is! String ||
        pair.isEmpty) {
      return null;
    }
    return AndroidCallAction(
      id,
      verb == 'answer',
      DateTime.fromMillisecondsSinceEpoch(expiry),
      account,
      pair,
    );
  }

  bool appliesTo({
    required String id,
    required String? account,
    required String? pair,
    required DateTime now,
  }) =>
      callId == id &&
      accountId == account &&
      pairId == pair &&
      expiresAt.isAfter(now);
}

class NativeCallBridge {
  static const _trialEnabled = bool.fromEnvironment('PAIRZEE_NATIVE_CALL_UI');
  static bool get available =>
      _trialEnabled &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android;
  static const _channel = MethodChannel('app.pairzee/native_calls');
  static bool enrolled = false;
  static int _scopeRevision = 0;

  static Future<void> syncScope(String? accountId, String? pairId) async {
    if (!available) return;
    final revision = ++_scopeRevision;
    try {
      final allowed = await _channel.invokeMethod<bool>('scope', {
        'accountId': accountId,
        'pairId': pairId,
      });
      if (revision == _scopeRevision) enrolled = allowed == true;
    } catch (_) {
      if (revision == _scopeRevision) enrolled = false;
    }
  }

  static bool isNativeEvent(Map<String, dynamic> data) =>
      data['type'] == 'native_call_ring_v2' ||
      data['type'] == 'native_call_dismiss_v2';

  static Future<void> receive(Map<String, dynamic> data) async {
    if (!available || !isNativeEvent(data)) return;
    try {
      await _channel.invokeMethod<bool>('push', data);
    } catch (_) {
      debugPrint('Pairzee native call: presentation bridge unavailable');
    }
  }

  // A null result means permission management is not supported on this device.
  static Future<bool?> fullScreenAccess() async {
    if (!available) return null;
    try {
      return await _channel.invokeMethod<bool>('fullScreenAccess');
    } catch (_) {
      return null;
    }
  }

  static Future<bool> openFullScreenSettings() async {
    if (!available) return false;
    try {
      return await _channel.invokeMethod<bool>('openFullScreenSettings') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> presentForeground(Map<String, String> data) async {
    if (!available) return false;
    try {
      return await _channel.invokeMethod<bool>('foreground', data) ?? false;
    } catch (_) {
      return false;
    }
  }

  static void setActionListener(VoidCallback? listener) {
    if (!available) return;
    _channel.setMethodCallHandler(
      listener == null
          ? null
          : (method) async {
              if (method.method == 'actionReady') listener();
            },
    );
  }

  static Future<AndroidCallAction?> consumeAction() async {
    if (!available) return null;
    try {
      return AndroidCallAction.parse(
        await _channel.invokeMapMethod<dynamic, dynamic>('consume'),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> dismiss(String id) async {
    if (!available) return;
    try {
      await _channel.invokeMethod<bool>('dismiss', {'callId': id});
    } catch (_) {}
  }
}
