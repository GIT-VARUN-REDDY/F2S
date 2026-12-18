import 'package:dio/dio.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'config.dart';
import 'background_update_coordinator.dart';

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
  static const _releaseApi =
      'https://api.github.com/repos/GIT-VARUN-REDDY/pairzee-app/releases/latest';
  static const _nextReleaseApi =
      'https://api.github.com/repos/GIT-VARUN-REDDY/pairzee-app/releases?per_page=30';
  static final _nextTag = RegExp(r'^v(\d+\.\d+\.\d+)-fresh-install$');

  static final _downloads = BackgroundUpdateCoordinator(
    begin: (version, url) async =>
        await _channel.invokeMapMethod<String, dynamic>(
            'startUpdateDownload', {'version': version, 'url': url}) ??
        const {},
    read: () async =>
        await _channel.invokeMapMethod<String, dynamic>('getUpdateDownload') ??
        const {},
    launch: (explicit) async =>
        await _channel.invokeMethod<String>('installDownloadedUpdate', {
          'expectedSha256': AppConfig.expectedCertSha256,
          'explicit': explicit,
        }) ??
        'notReady',
    openPermissionSettings: () async {
      await _channel.invokeMethod<bool>('openInstallPermissionSettings');
    },
  );

  static final messengerKey = GlobalKey<ScaffoldMessengerState>();
  static bool _watchedPermission = false;
  static String? _permissionNoticeVersion;

  static void _monitorDownloads() {
    if (!_watchedPermission) {
      _watchedPermission = true;
      _downloads.addListener(() {
        final version = _downloads.version;
        if (!_downloads.needsPermission ||
            version == null ||
            version == _permissionNoticeVersion) {
          return;
        }
        final messenger = messengerKey.currentState;
        if (messenger == null) return;
        _permissionNoticeVersion = version;
        messenger.showSnackBar(SnackBar(
          content: const Text(
              'Pairzee update downloaded. Allow installs to finish.'),
          action: SnackBarAction(
            label: 'Open settings',
            onPressed: () => unawaited(_downloads.refresh(explicit: true)),
          ),
        ));
      });
    }
    _downloads.monitor();
  }

  static final _stableVersion =
      RegExp(r'^[vV]?\d+\.\d+\.\d+(?:\+[0-9A-Za-z.-]+)?$');
  static final _installedPrerelease = RegExp(
    r'^([vV]?\d+\.\d+\.\d+)-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*(?:\+[0-9A-Za-z.-]+)?$',
  );

  static List<int>? _parseInstalled(String value) {
    final base = _installedPrerelease.firstMatch(value.trim())?.group(1);
    return _parseSemver(base ?? value);
  }

  static Future<String> _installedVersion() async {
    final res =
        await _channel.invokeMapMethod<String, dynamic>('getAppVersion');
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
    final parts = value
        .replaceFirst(RegExp(r'^[vV]'), '')
        .split('+')
        .first
        .split('.')
        .map(int.tryParse)
        .toList();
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

  static Dio _releaseClient() => Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 7),
      receiveTimeout: const Duration(seconds: 8),
      headers: {'Accept': 'application/vnd.github+json'},
    ));
  static Future<Map<String, dynamic>> _loadRelease() async {
    final res = await _releaseClient().get<Map<String, dynamic>>(_releaseApi);
    if (res.data == null) throw const FormatException('Empty release response');
    return res.data!;
  }

  static Future<List<dynamic>> _loadNextReleases() async {
    final res = await _releaseClient().get<List<dynamic>>(_nextReleaseApi);
    if (res.data == null) throw const FormatException('Empty release list');
    return res.data!;
  }

  static Map<String, dynamic>? _latestNextRelease(List<dynamic> releases) {
    Map<String, dynamic>? best;
    String? bestVersion;
    for (final release in releases.whereType<Map<String, dynamic>>()) {
      final tag = release['tag_name'];
      final version = tag is String ? _nextTag.firstMatch(tag)?.group(1) : null;
      if (version == null ||
          release['draft'] != false ||
          release['prerelease'] != false) {
        continue;
      }
      if (bestVersion == null || isNewerVersion(version, bestVersion)) {
        bestVersion = version;
        best = release;
      }
    }
    return best;
  }

  static String? _verifiedAsset(Object? assets, String tag, String filename) {
    if (assets is! List) return null;
    for (final asset in assets.whereType<Map>()) {
      if (asset['name'] != filename ||
          asset['state'] != 'uploaded' ||
          asset['size'] is! int ||
          (asset['size'] as int) <= 0) {
        continue;
      }
      final raw = asset['browser_download_url'];
      final uri = raw is String ? Uri.tryParse(raw) : null;
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host != 'github.com' ||
          uri.userInfo.isNotEmpty ||
          uri.hasPort ||
          uri.hasQuery ||
          uri.hasFragment) {
        continue;
      }
      final path = uri.pathSegments;
      if (path.length == 6 &&
          path[0].toLowerCase() == 'git-varun-reddy' &&
          path[1] == 'pairzee-app' &&
          path[2] == 'releases' &&
          path[3] == 'download' &&
          path[4] == tag &&
          path[5] == filename) {
        return uri.toString();
      }
    }
    return null;
  }

  static Future<UpdateCheckResult> checkForUpdate({
    bool ignoreDismissed = false,
    Future<Map<String, dynamic>> Function()? loadRelease,
    Future<List<dynamic>> Function()? loadNextReleases,
    bool separateInstall = AppConfig.separateInstall,
    Future<String> Function()? loadInstalledVersion,
    Future<String?> Function()? loadDismissedVersion,
  }) async {
    Map<String, dynamic> data;
    try {
      if (separateInstall) {
        final candidate =
            _latestNextRelease(await (loadNextReleases ?? _loadNextReleases)());
        if (candidate == null) {
          return const UpdateCheckResult(UpdateCheckStatus.upToDate);
        }
        data = candidate;
      } else {
        data = await (loadRelease ?? _loadRelease)();
      }
    } catch (_) {
      return const UpdateCheckResult(UpdateCheckStatus.unavailable,
          message:
              'Couldn’t check for updates. Check your connection and try again.');
    }

    final rawTag = data['tag_name'];
    final nextVersion =
        separateInstall && rawTag is String ? _nextTag.firstMatch(rawTag)?.group(1) : null;
    if (rawTag is! String ||
        (separateInstall ? nextVersion == null : _parseSemver(rawTag) == null) ||
        data['draft'] != false ||
        data['prerelease'] != false) {
      return const UpdateCheckResult(UpdateCheckStatus.unavailable,
          message:
              'Couldn’t read the latest Pairzee release. Try again later.');
    }
    final tag = rawTag.trim();
    final filename = nextVersion == null
        ? 'pairzee.apk'
        : 'pairzee-$nextVersion-fresh-install.apk';
    final url = _verifiedAsset(data['assets'], tag, filename);
    if (url == null) {
      return const UpdateCheckResult(UpdateCheckStatus.unavailable,
          message:
              'The latest release doesn’t have a valid Android installer yet.');
    }

    final String current;
    try {
      current = await (loadInstalledVersion ?? _installedVersion)();
      if (_parseInstalled(current) == null) {
        throw const FormatException('Unknown version');
      }
    } catch (_) {
      return const UpdateCheckResult(UpdateCheckStatus.unavailable,
          message:
              'Couldn’t read your installed version. Try reopening Pairzee.');
    }
    if (!isNewerVersion(nextVersion ?? tag, current)) {
      return const UpdateCheckResult(UpdateCheckStatus.upToDate);
    }

    final version = nextVersion ?? tag.replaceFirst(RegExp(r'^[vV]'), '');
    if (!ignoreDismissed) {
      try {
        final dismissed = loadDismissedVersion != null
            ? await loadDismissedVersion()
            : (await SharedPreferences.getInstance()).getString(_dismissKey);
        if (dismissed == version) {
          return const UpdateCheckResult(UpdateCheckStatus.dismissed);
        }
      } catch (_) {
        // Failure to read a preference must not hide a valid update.
      }
    }
    final rawNotes = data['body'];
    final body = rawNotes is String ? rawNotes.trim() : '';
    return UpdateCheckResult(UpdateCheckStatus.updateAvailable,
        update: AppUpdateInfo(
          version: version,
          downloadUrl: url,
          notes: body.isNotEmpty ? body : 'Bug fixes and improvements.',
        ));
  }

  static Future<void> checkAndPrompt(BuildContext context,
      {bool manual = false}) async {
    if (!kReleaseMode) {
      if (manual) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'This test build doesn’t install updates from the public app.'),
        ));
      }
      return;
    }
    _monitorDownloads();
    final result = await checkForUpdate(ignoreDismissed: manual);
    if (!context.mounted) return;
    if (result.update case final info?) {
      if (manual ||
          _downloads.version != info.version ||
          _downloads.state == 'failed') {
        await showUpdateSheet(context, info);
      }
    } else if (manual) {
      final message = result.status == UpdateCheckStatus.upToDate
          ? 'You are on the latest version of Pairzee.'
          : (result.message ?? 'Couldn’t confirm the latest version.');
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  static Future<void> showUpdateSheet(
    BuildContext context,
    AppUpdateInfo info, {
    @visibleForTesting BackgroundUpdateCoordinator? coordinator,
  }) async {
    final downloads = coordinator ?? _downloads;
    downloads.monitor();
    await showDialog<void>(
      context: context,
      useSafeArea: false,
      barrierDismissible: false,
      builder: (_) => Dialog.fullscreen(
        child: _UpdateSheet(info: info, downloads: downloads),
      ),
    );
  }
}

class _UpdateSheet extends StatefulWidget {
  const _UpdateSheet({required this.info, required this.downloads});
  final AppUpdateInfo info;
  final BackgroundUpdateCoordinator downloads;

  @override
  State<_UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<_UpdateSheet> {
  Future<void> _startUpdate() async {
    final downloads = widget.downloads;
    if (downloads.version == widget.info.version &&
        (downloads.state == 'ready' || downloads.state == 'offered')) {
      await downloads.refresh(explicit: true);
    } else {
      await downloads.start(widget.info.version, widget.info.downloadUrl);
    }
  }

  Future<void> _dismissForVersion() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(UpdateService._dismissKey, widget.info.version);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.downloads,
        builder: (context, _) => _contents(context),
      );

  Widget _contents(BuildContext context) {
    final downloads = widget.downloads;
    final current = downloads.version == widget.info.version;
    final downloading =
        downloads.starting || current && downloads.state == 'running';
    final ready =
        current && (downloads.state == 'ready' || downloads.state == 'offered');
    final needsPermission = current && downloads.needsPermission;
    final progress = current ? downloads.progress : null;
    final error = downloads.error;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final paper = dark ? Colors.black : Colors.white;
    final ink = dark ? Colors.white : Colors.black;
    final muted = dark ? const Color(0xFFBBBBBB) : const Color(0xFF505050);
    final rail = dark ? const Color(0xFF2D2D2D) : const Color(0xFFE4E4E4);
    final tt = Theme.of(context).textTheme;
    return ColoredBox(
      key: const ValueKey('update-page-background'),
      color: paper,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, viewport) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: (viewport.maxHeight - 48).clamp(0.0, double.infinity).toDouble()),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Icon(Icons.system_update_outlined, size: 38, color: ink),
                      ),
                      const SizedBox(height: 24),
                      Text('PAIRZEE  /  VERSION ${widget.info.version}',
                          style: tt.labelMedium?.copyWith(
                              color: muted, fontWeight: FontWeight.w700, letterSpacing: 1.3)),
                      const SizedBox(height: 8),
                      Text(
                        downloading ? 'Downloading update…'
                            : ready ? 'Ready to install' : 'Update available',
                        style: tt.headlineLarge?.copyWith(
                            color: ink, fontWeight: FontWeight.w800, height: 1.08),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        downloading
                            ? 'You can leave this screen. The download keeps going.'
                            : ready
                                ? 'Confirm the update in Android’s installer.'
                                : widget.info.notes,
                        style: tt.bodyLarge?.copyWith(color: muted, height: 1.45),
                      ),
                      if (needsPermission) ...[
                        const SizedBox(height: 12),
                        Text('Allow installs from Pairzee in Android Settings, then return to finish installing.',
                            style: tt.bodyMedium?.copyWith(color: ink)),
                      ],
                      if (error != null) ...[
                        const SizedBox(height: 12),
                        Text(error, style: tt.bodyMedium?.copyWith(
                            color: ink, fontWeight: FontWeight.w700)),
                      ],
                      const SizedBox(height: 26),
                      if (downloading) ...[
                        LinearProgressIndicator(value: progress, minHeight: 5,
                            borderRadius: BorderRadius.circular(8),
                            color: ink, backgroundColor: rail),
                        if (progress != null) ...[
                          const SizedBox(height: 8),
                          Text('${(progress * 100).round()}%',
                              style: tt.labelLarge?.copyWith(color: muted)),
                        ],
                      ] else
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                              backgroundColor: ink, foregroundColor: paper,
                              minimumSize: const Size(48, 52)),
                          onPressed: _startUpdate,
                          icon: Icon(ready ? Icons.install_mobile_outlined : Icons.download_rounded),
                          label: Text(needsPermission
                              ? 'Open Android settings'
                              : ready ? 'Install update' : 'Update now'),
                        ),
                      const SizedBox(height: 8),
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: muted,
                            minimumSize: const Size(48, 48)),
                        onPressed: downloading || ready
                            ? () => Navigator.pop(context)
                            : _dismissForVersion,
                        child: Text(downloading ? 'Continue in background' : ready ? 'Close' : 'Later'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
