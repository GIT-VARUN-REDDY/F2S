import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Build-time & persisted runtime endpoints for Pairzee Mobile.
/// Zero backend credentials or private API keys live in this client.
class AppConfig {
  static const String defaultApiUrl = String.fromEnvironment(
    'API_URL',
    defaultValue: 'https://pairzee-api.onrender.com',
  );

  static const String defaultGoogleClientId = String.fromEnvironment(
    'GOOGLE_CLIENT_ID',
    defaultValue: '',
  );

  /// Selects the fresh-install update channel instead of the legacy channel.
  static const bool separateInstall =
      bool.fromEnvironment('PAIRZEE_SEPARATE_INSTALL');

  /// SHA-256 of the official Pairzee release APK signing certificate.
  static const String expectedCertSha256 = String.fromEnvironment(
    'EXPECTED_CERT_SHA256',
    defaultValue: '1746da72c6d7126763ee08d138491d4a942393b30c98a6f4f5f6d483fd518a29',
  );

  static const String _retiredPairzeeApiUrl = 'https://f2s-3xfa.onrender.com';
  static const String _prefApiKey = 'pairzee.api_url';
  static const String _prefThemeKey = 'pairzee.theme_mode';

  static String _apiUrl = defaultApiUrl;
  static String get apiUrl => _apiUrl;

  static Future<void> load({SharedPreferences? preferences}) async {
    final prefs = preferences ?? await SharedPreferences.getInstance();
    _apiUrl = defaultApiUrl;
    final saved = prefs.getString(_prefApiKey);
    if (saved != null && saved.trim().isNotEmpty) {
      final candidate = normalizeBaseUrl(saved);
      // The old official host no longer serves Pairzee. Leave other overrides alone.
      if (candidate == _retiredPairzeeApiUrl && candidate != defaultApiUrl) {
        await prefs.remove(_prefApiKey);
        return;
      }
      if (!kReleaseMode || candidate.startsWith('https://')) {
        _apiUrl = candidate;
      }
    }
  }

  static Future<void> setApiUrl(String raw) async {
    final normalized = normalizeBaseUrl(raw);
    if (kReleaseMode && !normalized.startsWith('https://')) {
      throw ArgumentError('Release builds require an https:// API endpoint.');
    }
    _apiUrl = normalized;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefApiKey, normalized);
  }

  static Future<void> resetApiUrl() async {
    _apiUrl = defaultApiUrl;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefApiKey);
  }

  static Future<String?> loadThemePref() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefThemeKey);
  }

  static Future<void> saveThemePref(String mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefThemeKey, mode);
  }

  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.endsWith('/api')) {
      trimmed = trimmed.substring(0, trimmed.length - 4);
    }
    return trimmed;
  }
}

