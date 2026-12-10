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
  testWidgets('tapping away does not cancel the download or installer',
      (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    var job = 'idle';
    var starts = 0;
    final launches = <bool>[];
    final coordinator = BackgroundUpdateCoordinator(
      pollInterval: const Duration(seconds: 1),
      begin: (version, url) async {
        expect(version, _candidate.version);
        expect(url, _candidate.downloadUrl);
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
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Update available'), findsNothing);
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
      begin: (_, __) async => fail('Do not restart an existing download'),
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
      begin: (_, __) async => fail('Do not restart a ready download'),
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
}
