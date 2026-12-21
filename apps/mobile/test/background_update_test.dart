import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/core/background_update_coordinator.dart';
import 'package:pairzee/core/update_service.dart';
import 'package:pairzee/theme/pairzee_theme.dart';

const _candidate = AppUpdateInfo(
  version: '1.0.10',
  downloadUrl:
      'https://github.com/GIT-VARUN-REDDY/pairzee-app/releases/download/v1.0.10/pairzee.apk',
  notes: 'Background installer',
  expectedBytes: 100,
);

void _background(WidgetTester tester) {
  for (final state in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

void _foreground(WidgetTester tester) {
  for (final state in [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(state);
  }
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('update fills a small screen in ${brightness.name}',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 540));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final coordinator = BackgroundUpdateCoordinator(
        begin: (_, __, ___) async =>
            {'state': 'running', 'version': _candidate.version},
        read: () async => {'state': 'idle'},
        launch: (_) async => 'notReady',
        openPermissionSettings: () async {},
      );
      addTearDown(coordinator.dispose);
      await tester.pumpWidget(MaterialApp(
        theme: buildPairzeeTheme(brightness),
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                      onPressed: () => unawaited(UpdateService.showUpdateSheet(
                        context,
                        _candidate,
                        coordinator: coordinator,
                      )),
                      child: const Text('Show update'),
                    ))),
      ));
      await tester.tap(find.text('Show update'));
      await tester.pumpAndSettle();
      final finder = find.byKey(const ValueKey('update-page-background'));
      expect(tester.widget<ColoredBox>(finder).color,
          brightness == Brightness.light ? Colors.white : Colors.black);
      expect(tester.getSize(finder), const Size(320, 540));
      expect(find.text('Update now'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('tapping away does not cancel the download or installer',
      (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    var job = 'idle';
    var starts = 0;
    final launches = <bool>[];
    final coordinator = BackgroundUpdateCoordinator(
      pollInterval: const Duration(seconds: 1),
      begin: (version, url, expectedBytes) async {
        expect(version, _candidate.version);
        expect(url, _candidate.downloadUrl);
        expect(expectedBytes, 100);
        starts++;
        job = 'running';
        return {'state': job, 'version': version};
      },
      read: () async => {
        'state': job,
        if (job != 'idle') 'version': _candidate.version,
      },
      launch: (explicit) async {
        launches.add(explicit);
        job = 'offered';
        return 'offered';
      },
      openPermissionSettings: () async => fail('Not needed'),
    );
    addTearDown(coordinator.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: buildPairzeeTheme(Brightness.light),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => unawaited(UpdateService.showUpdateSheet(
              context,
              _candidate,
              coordinator: coordinator,
            )),
            child: const Text('Check for update'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Check for update'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Update now'));
    await tester.pump();
    expect(starts, 1);
    expect(find.text('You can leave this screen. The download keeps going.'),
        findsOneWidget);
    await tester.tap(find.text('Continue in background'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const ValueKey('update-page-background')), findsNothing);
    job = 'ready';
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(launches, [false]);
    expect(starts, 1);
  });

  testWidgets('a ready download opens only after returning to the app',
      (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    var state = 'running';
    final launches = <bool>[];
    final coordinator = BackgroundUpdateCoordinator(
      pollInterval: const Duration(seconds: 1),
      begin: (_, __, ___) async => fail('Do not restart an existing download'),
      read: () async => {'state': state, 'version': _candidate.version},
      launch: (explicit) async {
        launches.add(explicit);
        state = 'offered';
        return 'offered';
      },
      openPermissionSettings: () async => fail('Not needed'),
    );
    addTearDown(coordinator.dispose);
    coordinator.monitor();
    await tester.pump();
    _background(tester);
    state = 'ready';
    await tester.pump(const Duration(seconds: 4));
    expect(launches, isEmpty);
    _foreground(tester);
    await tester.pump();
    expect(launches, [false]);
    _background(tester);
    _foreground(tester);
    await tester.pump();
    expect(launches, [false], reason: 'Do not re-open a dismissed installer');
  });

  testWidgets('permission settings are opened only from an explicit tap',
      (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    var allowed = false;
    var settingsOpened = 0;
    final attempts = <bool>[];
    final coordinator = BackgroundUpdateCoordinator(
      begin: (_, __, ___) async => fail('Do not restart a ready download'),
      read: () async => {'state': 'ready', 'version': _candidate.version},
      launch: (explicit) async {
        attempts.add(explicit);
        return allowed ? 'offered' : 'needsPermission';
      },
      openPermissionSettings: () async => settingsOpened++,
    );
    addTearDown(coordinator.dispose);
    coordinator.monitor();
    await tester.pump();
    expect(coordinator.needsPermission, isTrue);
    expect(settingsOpened, 0);
    await coordinator.refresh(explicit: true);
    expect(settingsOpened, 1);
    _background(tester);
    allowed = true;
    _foreground(tester);
    await tester.pump();
    expect(attempts, [false, true, true]);
    expect(coordinator.state, 'offered');
  });
  testWidgets(
      'keeps percent and paused or failed state visible after dismissal',
      (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    var snapshot = <String, dynamic>{'state': 'idle'};
    final coordinator = BackgroundUpdateCoordinator(
      begin: (version, url, size) async {
        expect(size, 100);
        return snapshot = {
          'state': 'running',
          'version': version,
          'received': 25,
          'total': size
        };
      },
      read: () async => snapshot,
      launch: (_) async => 'deferred',
      openPermissionSettings: () async {},
    );
    addTearDown(coordinator.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
            builder: (context) => Column(children: [
                  TextButton(
                    onPressed: () => UpdateService.showUpdateSheet(
                      context,
                      _candidate,
                      coordinator: coordinator,
                    ),
                    child: const Text('Check'),
                  ),
                  ListenableBuilder(
                    listenable: coordinator,
                    builder: (_, __) => UpdateStatusCard(
                      downloads: coordinator,
                      openStatus: () => UpdateService.showUpdateSheet(
                        context,
                        _candidate,
                        coordinator: coordinator,
                      ),
                    ),
                  ),
                ])),
      ),
    ));
    await tester.tap(find.text('Check'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Update now'));
    await tester.pumpAndSettle();
    expect(find.text('25%'), findsOneWidget);
    await tester.tap(find.text('Continue in background'));
    await tester.pumpAndSettle();
    expect(find.text('Downloading… · 25%'), findsOneWidget);
    snapshot = {...snapshot, 'state': 'paused', 'detail': 'wifi'};
    await coordinator.refresh();
    await tester.pump();
    expect(find.text('Waiting for Wi-Fi · 25%'), findsOneWidget);
    snapshot = {...snapshot, 'state': 'failed', 'detail': 'storage'};
    await coordinator.refresh();
    await tester.pump();
    await tester.tap(find.text('Update failed. View options'));
    await tester.pumpAndSettle();
    expect(find.text('Not enough space for the update.'), findsOneWidget);
    expect(find.text('Retry download'), findsOneWidget);
    expect(find.text('Download in browser instead'), findsOneWidget);
  });

  testWidgets('rechecks completion if the app resumes during an older read',
      (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final firstRead = Completer<Map<String, dynamic>>();
    var reads = 0;
    var launches = 0;
    final coordinator = BackgroundUpdateCoordinator(
      begin: (_, __, ___) async => fail('Do not restart download'),
      read: () async {
        if (++reads == 1) return firstRead.future;
        return {
          'state': launches > 0 ? 'offered' : 'ready',
          'version': '1.0.17'
        };
      },
      launch: (_) async {
        launches++;
        return 'offered';
      },
      openPermissionSettings: () async {},
    );
    addTearDown(coordinator.dispose);
    coordinator.monitor();
    _background(tester);
    _foreground(tester);
    firstRead.complete({'state': 'idle'});
    await tester.pump();
    expect(reads, 2);
    expect(launches, 1);
    expect(coordinator.state, 'offered');
  });

  testWidgets('unknown totals still show transferred bytes', (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final coordinator = BackgroundUpdateCoordinator(
      begin: (_, __, ___) async => fail('Do not restart download'),
      read: () async => {
        'state': 'running',
        'version': '1.0.17',
        'received': 5242880,
        'total': -1
      },
      launch: (_) async => 'notReady',
      openPermissionSettings: () async {},
    );

    coordinator.monitor();
    await tester.pump();
    expect(coordinator.progress, isNull);
    expect(coordinator.progressText, '5.0 MB downloaded');
    coordinator.dispose();
  });
}
