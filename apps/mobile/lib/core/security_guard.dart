import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'config.dart';

class SecurityReport {
  const SecurityReport({
    required this.passed,
    required this.tampered,
    required this.debuggableInRelease,
    required this.debuggerAttached,
    required this.hasRootSignals,
    required this.signingSha256,
  });

  final bool passed;
  final bool tampered;
  final bool debuggableInRelease;
  final bool debuggerAttached;
  final bool hasRootSignals;
  final String signingSha256;
}

/// Direct-APK-compatible runtime integrity & screen protection.
class SecurityGuard {
  static const MethodChannel _ch = MethodChannel('app.pairzee/security');

  static Future<SecurityReport> verifyAppIntegrity() async {
    if (!kReleaseMode || defaultTargetPlatform != TargetPlatform.android) {
      return const SecurityReport(
        passed: true,
        tampered: false,
        debuggableInRelease: false,
        debuggerAttached: false,
        hasRootSignals: false,
        signingSha256: '',
      );
    }

    try {
      final raw = await _ch.invokeMapMethod<String, dynamic>('inspectIntegrity') ?? {};
      final isDebuggable = raw['isDebuggable'] == true;
      final isDebugger = raw['isDebugger'] == true;
      final hasRoot = raw['hasRootSignals'] == true;
      final sig = (raw['signingSha256'] as String? ?? '').toLowerCase();

      final expected = AppConfig.expectedCertSha256.toLowerCase();
      final certMismatch = expected.isNotEmpty && sig.isNotEmpty && sig != expected;
      final passed = !isDebuggable && !isDebugger && !certMismatch;

      return SecurityReport(
        passed: passed,
        tampered: certMismatch,
        debuggableInRelease: isDebuggable,
        debuggerAttached: isDebugger,
        hasRootSignals: hasRoot,
        signingSha256: sig,
      );
    } catch (_) {
      return const SecurityReport(
        passed: true,
        tampered: false,
        debuggableInRelease: false,
        debuggerAttached: false,
        hasRootSignals: false,
        signingSha256: '',
      );
    }
  }

  static Future<void> setSecureScreen(bool enabled) async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _ch.invokeMethod('setSecureScreen', {'enabled': enabled});
    } catch (_) {
      // Best-effort FLAG_SECURE toggle.
    }
  }
}

