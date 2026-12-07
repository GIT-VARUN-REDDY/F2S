import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/pairzee_theme.dart';
import 'config.dart';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.version,
    required this.downloadUrl,
    required this.notes,
  });

  final String version;
  final String downloadUrl;
  final String notes;
}

enum UpdateCheckStatus { updateAvailable, upToDate, dismissed, unavailable }

class UpdateCheckResult {
  const UpdateCheckResult(this.status, {this.update, this.message});
  final UpdateCheckStatus status;
  final AppUpdateInfo? update;
  final String? message;
}

class UpdateService {
  static const _channel = MethodChannel('app.pairzee/security');
  static const _dismissKey = 'pairzee.dismissed_update_version';
  static const _releaseApi = 'https://api.github.com/repos/GIT-VARUN-REDDY/pairzee-app/releases/latest';

  static final _stableVersion = RegExp(r'^[vV]?\d+\.\d+\.\d+(?:\+[0-9A-Za-z.-]+)?$');
  static final _installedPrerelease = RegExp(
    r'^([vV]?\d+\.\d+\.\d+)-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*(?:\+[0-9A-Za-z.-]+)?$',
  );

  static List<int>? _parseInstalled(String value) {
    final base = _installedPrerelease.firstMatch(value.trim())?.group(1);
    return _parseSemver(base ?? value);
  }


  static Future<String> _installedVersion() async {
    final res = await _channel.invokeMapMethod<String, dynamic>('getAppVersion');
    final value = res?['versionName'];
    if (value is! String || _parseInstalled(value) == null) {
      throw const FormatException('Unknown installed version');
    }
    return value;
  }

  /// Profile display can show a placeholder; update checks must not guess.
  static Future<String> currentVersion() async {
    try {
      return await _installedVersion();
    } catch (_) {
      return 'Unknown';
    }
  }

  static List<int>? _parseSemver(String raw) {
    final value = raw.trim();
    if (!_stableVersion.hasMatch(value)) return null;
    final parts = value.replaceFirst(RegExp(r'^[vV]'), '').split('+').first
        .split('.').map(int.tryParse).toList();
    return parts.any((v) => v == null) ? null : parts.cast<int>();
  }

  static bool isNewerVersion(String remoteTag, String installedVersion) {
    final r = _parseSemver(remoteTag);
    final c = _parseInstalled(installedVersion);
    if (r == null || c == null) return false;
    for (int i = 0; i < 3; i++) {
      if (r[i] > c[i]) return true;
      if (r[i] < c[i]) return false;
    }
    return _installedPrerelease.hasMatch(installedVersion.trim());
  }

  static Future<Map<String, dynamic>> _loadRelease() async {
    final dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 7),
      receiveTimeout: const Duration(seconds: 8),
      headers: {'Accept': 'application/vnd.github+json'},
    ));
    final res = await dio.get<Map<String, dynamic>>(_releaseApi);
    if (res.data == null) throw const FormatException('Empty release response');
    return res.data!;
  }

  static String? _verifiedAsset(Object? assets, String tag) {
    if (assets is! List) return null;
    for (final asset in assets.whereType<Map>()) {
      if (asset['name'] != 'pairzee.apk' || asset['state'] != 'uploaded' ||
          asset['size'] is! int || (asset['size'] as int) <= 0) {
        continue;
      }
      final raw = asset['browser_download_url'];
      final uri = raw is String ? Uri.tryParse(raw) : null;
      if (uri == null || uri.scheme != 'https' || uri.host != 'github.com' ||
          uri.userInfo.isNotEmpty || uri.hasPort || uri.hasQuery || uri.hasFragment) {
        continue;
      }
      final path = uri.pathSegments;
      if (path.length == 6 &&
          path[0].toLowerCase() == 'git-varun-reddy' && path[1] == 'pairzee-app' &&
          path[2] == 'releases' && path[3] == 'download' && path[4] == tag &&
          path[5] == 'pairzee.apk') {
        return uri.toString();
      }
    }
    return null;
  }

  static Future<UpdateCheckResult> checkForUpdate({
    bool ignoreDismissed = false,
    Future<Map<String, dynamic>> Function()? loadRelease,
    Future<String> Function()? loadInstalledVersion,
    Future<String?> Function()? loadDismissedVersion,
  }) async {
    Map<String, dynamic> data;
    try {
      data = await (loadRelease ?? _loadRelease)();
    } catch (_) {
      return const UpdateCheckResult(UpdateCheckStatus.unavailable,
        message: 'Couldn’t check for updates. Check your connection and try again.');
    }

    final rawTag = data['tag_name'];
    if (rawTag is! String || _parseSemver(rawTag) == null ||
        data['draft'] != false || data['prerelease'] != false) {
      return const UpdateCheckResult(UpdateCheckStatus.unavailable,
        message: 'Couldn’t read the latest Pairzee release. Try again later.');
    }
    final tag = rawTag.trim();
    final url = _verifiedAsset(data['assets'], tag);
    if (url == null) {
      return const UpdateCheckResult(UpdateCheckStatus.unavailable,
        message: 'The latest release doesn’t have a valid Android installer yet.');
    }

    final String current;
    try {
      current = await (loadInstalledVersion ?? _installedVersion)();
      if (_parseInstalled(current) == null) throw const FormatException('Unknown version');
    } catch (_) {
      return const UpdateCheckResult(UpdateCheckStatus.unavailable,
        message: 'Couldn’t read your installed version. Try reopening Pairzee.');
    }
    if (!isNewerVersion(tag, current)) {
      return const UpdateCheckResult(UpdateCheckStatus.upToDate);
    }

    final version = tag.replaceFirst(RegExp(r'^[vV]'), '');
    if (!ignoreDismissed) {
      try {
        final dismissed = loadDismissedVersion != null
            ? await loadDismissedVersion()
            : (await SharedPreferences.getInstance()).getString(_dismissKey);
        if (dismissed == version) return const UpdateCheckResult(UpdateCheckStatus.dismissed);
      } catch (_) {
        // Failure to read a preference must not hide a valid update.
      }
    }
    final rawNotes = data['body'];
    final body = rawNotes is String ? rawNotes.trim() : '';
    return UpdateCheckResult(UpdateCheckStatus.updateAvailable, update: AppUpdateInfo(
      version: version, downloadUrl: url,
      notes: body.isNotEmpty ? body : 'Bug fixes and improvements.',
    ));
  }

  static Future<void> checkAndPrompt(BuildContext context, {bool manual = false}) async {
    if (!kReleaseMode) {
      if (manual) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('This test build doesn’t install updates from the public app.'),
        ));
      }
      return;
    }
    final result = await checkForUpdate(ignoreDismissed: manual);
    if (!context.mounted) return;
    if (result.update case final info?) {
      await showUpdateSheet(context, info);
    } else if (manual) {
      final message = result.status == UpdateCheckStatus.upToDate
          ? 'You are on the latest version of Pairzee.'
          : (result.message ?? 'Couldn’t confirm the latest version.');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  static Future<void> showUpdateSheet(BuildContext context, AppUpdateInfo info) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _UpdateSheet(info: info),
    );
  }
}

class _UpdateSheet extends StatefulWidget {
  const _UpdateSheet({required this.info});
  final AppUpdateInfo info;

  @override
  State<_UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<_UpdateSheet> {
  bool _downloading = false;
  bool _needsPermission = false;
  double _progress = 0;
  String? _error;

  Future<void> _startUpdate() async {
    setState(() {
      _error = null;
      _needsPermission = false;
    });

    try {
      final canInstall = await UpdateService._channel.invokeMethod<bool>('canRequestPackageInstalls') ?? true;
      if (!canInstall) {
        setState(() => _needsPermission = true);
        await UpdateService._channel.invokeMethod('openInstallPermissionSettings');
        return;
      }

      setState(() {
        _downloading = true;
        _progress = 0;
      });

      final tempDir = await getTemporaryDirectory();
      final updateDir = Directory('${tempDir.path}/updates');
      if (!await updateDir.exists()) await updateDir.create(recursive: true);
      final apkFile = File('${updateDir.path}/pairzee-update.apk');
      if (await apkFile.exists()) await apkFile.delete();

      final dio = Dio(BaseOptions(receiveTimeout: const Duration(minutes: 5)));
      await dio.download(
        widget.info.downloadUrl,
        apkFile.path,
        onReceiveProgress: (received, total) {
          if (total > 0 && mounted) {
            setState(() => _progress = (received / total).clamp(0.0, 1.0));
          }
        },
      );

      if (!mounted) return;
      await UpdateService._channel.invokeMethod('installApk', {
        'path': apkFile.path,
        'expectedSha256': AppConfig.expectedCertSha256,
      });
      if (mounted) Navigator.pop(context);
    } on PlatformException catch (e) {
      if (mounted) {
        setState(() {
          _downloading = false;
          _error = e.message ?? 'Could not launch installer.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _downloading = false;
          _error = 'Download failed. Check your connection and try again.';
        });
      }
    }
  }

  Future<void> _dismissForVersion() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(UpdateService._dismissKey, widget.info.version);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return LiquidGlassCard(
      solid: true,
      radius: 28,
      margin: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(shape: BoxShape.circle, gradient: c.brandGrad),
                child: const Icon(Icons.system_update_rounded, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Update available', style: Theme.of(context).textTheme.titleLarge),
                    Text('Pairzee v${widget.info.version}', style: TextStyle(color: c.ember, fontWeight: FontWeight.w700, fontSize: 13)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(widget.info.notes, maxLines: 5, overflow: TextOverflow.ellipsis, style: TextStyle(color: c.ink2, height: 1.45)),
          if (_needsPermission) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: c.ember.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14)),
              child: Text(
                'Enable "Allow from this source" in Android Settings, then tap Update now again.',
                style: TextStyle(color: c.ink, fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(color: c.danger, fontSize: 13, fontWeight: FontWeight.w600)),
          ],
          const SizedBox(height: 16),
          if (_downloading) ...[
            Row(
              children: [
                const PairzeeDotLoader(compact: false),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Downloading update... ${(_progress * 100).round()}%', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: _progress > 0 ? _progress : null,
                          minHeight: 7,
                          color: c.ember,
                          backgroundColor: c.glass2,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ] else ...[
            PairzeeGradientButton(
              label: _needsPermission ? 'Retry update now' : 'Update now',
              icon: Icons.download_rounded,
              onPressed: _startUpdate,
            ),
            const SizedBox(height: 6),
            TextButton(onPressed: _dismissForVersion, child: const Text('Later')),
          ],
        ],
      ),
    );
  }
}

