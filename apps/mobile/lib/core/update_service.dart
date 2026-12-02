import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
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

class UpdateService {
  static const _channel = MethodChannel('app.pairzee/security');
  static const _dismissKey = 'pairzee.dismissed_update_version';
  static const _releaseApi = 'https://api.github.com/repos/GIT-VARUN-REDDY/pairzee-app/releases/latest';

  static Future<String> currentVersion() async {
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('getAppVersion');
      return (res?['versionName'] as String?) ?? '1.0.0';
    } catch (_) {
      return '1.0.0';
    }
  }

  static List<int> _parseSemver(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first.split('-').first;
    final parts = cleaned.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    while (parts.length < 3) {
      parts.add(0);
    }
    return parts.take(3).toList();
  }

  static bool isNewerVersion(String remoteTag, String installedVersion) {
    final r = _parseSemver(remoteTag);
    final c = _parseSemver(installedVersion);
    for (int i = 0; i < 3; i++) {
      if (r[i] > c[i]) return true;
      if (r[i] < c[i]) return false;
    }
    return false;
  }

  static Future<AppUpdateInfo?> checkForUpdate({bool ignoreDismissed = false}) async {
    try {
      final dio = Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 7),
        receiveTimeout: const Duration(seconds: 8),
        headers: {'Accept': 'application/vnd.github+json'},
      ));
      final res = await dio.get<Map<String, dynamic>>(_releaseApi);
      final data = res.data;
      if (data == null || data['draft'] == true) return null;

      final tag = (data['tag_name'] as String?) ?? '';
      if (tag.isEmpty) return null;

      final current = await currentVersion();
      if (!isNewerVersion(tag, current)) return null;

      final cleanVersion = tag.replaceFirst(RegExp(r'^[vV]'), '');
      if (!ignoreDismissed) {
        final prefs = await SharedPreferences.getInstance();
        if (prefs.getString(_dismissKey) == cleanVersion) return null;
      }

      final assets = (data['assets'] as List?)?.whereType<Map<String, dynamic>>() ?? const [];
      String? url;
      for (final a in assets) {
        if (a['name'] == 'pairzee.apk') {
          url = a['browser_download_url'] as String?;
          break;
        }
      }
      if (url == null || !url.startsWith('https://')) return null;

      final body = ((data['body'] as String?) ?? '').trim();
      return AppUpdateInfo(
        version: cleanVersion,
        downloadUrl: url,
        notes: body.isNotEmpty ? body : 'Bug fixes, speed improvements, and new features.',
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> checkAndPrompt(BuildContext context, {bool manual = false}) async {
    final info = await checkForUpdate(ignoreDismissed: manual);
    if (!context.mounted) return;
    if (info == null) {
      if (manual) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('You are on the latest version of Pairzee.')));
      }
      return;
    }
    await showUpdateSheet(context, info);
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

