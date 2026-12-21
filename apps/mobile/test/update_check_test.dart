import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/update_service.dart';

Map<String, dynamic> release(String tag, {List<Object?>? assets}) => {
      'draft': false,
      'prerelease': false,
      'tag_name': tag,
      'body': 'Notes',
      'assets': assets ??
          [
            {
              'name': 'pairzee.apk',
              'state': 'uploaded',
              'size': 5500,
              'browser_download_url':
                  'https://github.com/GIT-VARUN-REDDY/pairzee-app/releases/download/$tag/pairzee.apk',
            }
          ],
    };

void main() {
  test('a valid release at the same version is confirmed up to date', () async {
    final result = await UpdateService.checkForUpdate(
      loadRelease: () async => release('v1.0.0'),
      loadInstalledVersion: () async => '1.0.0',
    );
    expect(result.status, UpdateCheckStatus.upToDate);
  });

  test('offers a stable version over its beta but never a downgrade', () async {
    final upgrades = await UpdateService.checkForUpdate(
      loadRelease: () async => release('v1.0.2'),
      loadInstalledVersion: () async => '1.0.2-beta.6+8',
      loadDismissedVersion: () async => null,
    );
    expect(upgrades.status, UpdateCheckStatus.updateAvailable);
    expect(UpdateService.isNewerVersion('v1.0.1', '1.0.2-beta.6'), isFalse);
    expect(UpdateService.isNewerVersion('v1.0.2-beta.7', '1.0.2-beta.6'), isFalse);
  });

  test('network failure is not up to date', () async {
    final result = await UpdateService.checkForUpdate(
      loadRelease: () async => throw StateError('offline'),
    );
    expect(result.status, UpdateCheckStatus.unavailable);
    expect(result.message, contains('connection'));
  });

  test('malformed or draft and prerelease metadata are not up to date',
      () async {
    for (final data in [
      release('unparseable'),
      {...release('v1.0.0'), 'draft': true},
      {...release('v1.2.0'), 'prerelease': true},
    ]) {
      final result =
          await UpdateService.checkForUpdate(loadRelease: () async => data);
      expect(result.status, UpdateCheckStatus.unavailable);
    }
  });

  test('missing or unofficial APK is reported instead of up to date', () async {
    for (final assets in <List<Object?>>[
      [],
      [
        {
          'name': 'pairzee.apk',
          'state': 'uploaded',
          'size': 100,
          'browser_download_url': 'https://example.test/pairzee.apk'
        }
      ],
    ]) {
      final result = await UpdateService.checkForUpdate(
        loadRelease: () async => release('v1.2.0', assets: assets),
        loadInstalledVersion: () async => '1.0.0',
      );
      expect(result.status, UpdateCheckStatus.unavailable);
      expect(result.message, contains('installer'));
    }
  });

  test('failed native version lookup is not guessed', () async {
    final result = await UpdateService.checkForUpdate(
      loadRelease: () async => release('v1.2.0'),
      loadInstalledVersion: () async =>
          throw StateError('Platform channel unavailable'),
    );
    expect(result.status, UpdateCheckStatus.unavailable);
    expect(result.message, contains('installed'));
  });

  test('a newer official APK is offered; manual checks ignore later dismissal',
      () async {
    Future<UpdateCheckResult> check({bool manual = false}) =>
        UpdateService.checkForUpdate(
          ignoreDismissed: manual,
          loadRelease: () async => release('v1.2.0'),
          loadInstalledVersion: () async => '1.0.0+1',
          loadDismissedVersion: () async => '1.2.0',
        );
    expect((await check()).status, UpdateCheckStatus.dismissed);
    final manual = await check(manual: true);
    expect(manual.status, UpdateCheckStatus.updateAvailable);
    expect(manual.update?.version, '1.2.0');
  });

  group('fresh-install update channel', () {
    Map<String, dynamic> next(String version, {
      String? filename,
      String? url,
      bool draft = false,
      bool prerelease = false,
    }) {
      final tag = 'v$version-fresh-install';
      final name = filename ?? 'pairzee-$version-fresh-install.apk';
      return {
        'tag_name': tag,
        'draft': draft,
        'prerelease': prerelease,
        'assets': [
          {
            'name': name,
            'state': 'uploaded',
            'size': 1024,
            'browser_download_url': url ??
                'https://github.com/GIT-VARUN-REDDY/pairzee-app/releases/download/$tag/$name',
          },
        ],
      };
    }

    Future<UpdateCheckResult> check(List<Map<String, dynamic>> releases,
        {String installed = '1.0.13'}) {
      return UpdateService.checkForUpdate(
        separateInstall: true,
        loadRelease: () async => fail('Never check legacy Latest'),
        loadNextReleases: () async => releases,
        loadInstalledVersion: () async => installed,
        loadDismissedVersion: () async => null,
      );
    }

    test('picks the highest valid fresh-install version, not the first release', () async {
      final result = await check([
        next('1.0.14'),
        next('1.1.0', prerelease: true),
        next('2.0.0', draft: true),
        {'tag_name': 'v9.0.0', 'draft': false, 'prerelease': false},
        next('1.0.15'),
      ]);
      expect(result.status, UpdateCheckStatus.updateAvailable);
      expect(result.update?.version, '1.0.15');
      expect(result.update?.downloadUrl, endsWith('/v1.0.15-fresh-install/pairzee-1.0.15-fresh-install.apk'));
      expect(result.update?.expectedBytes, 1024);
    });

    test('never offers the installed or older fresh-install version', () async {
      expect((await check([next('1.0.12'), next('1.0.13')])).status,
          UpdateCheckStatus.upToDate);
    });

    test('rejects a legacy APK name and an off-site download link', () async {
      expect((await check([next('1.0.14', filename: 'pairzee.apk')])).status,
          UpdateCheckStatus.unavailable);
      expect((await check([next('1.0.14', url: 'https://example.org/pairzee-1.0.14-fresh-install.apk')])).status,
          UpdateCheckStatus.unavailable);
    });
  });
}
