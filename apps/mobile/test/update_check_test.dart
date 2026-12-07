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
}
