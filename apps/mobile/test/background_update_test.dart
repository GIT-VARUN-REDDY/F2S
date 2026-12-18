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
  for (final brightness in Brightness.values) {
    testWidgets('update fills a small screen in ${brightness.name}', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 540));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final coordinator = BackgroundUpdateCoordinator(
        begin: (_, __) async => {'state': 'running', 'version': _candidate.version},
        read: () async => {'state': 'idle'},
        launch: (_) async => 'notReady',
        openPermissionSettings: () async {},
      );
      addTearDown(coordinator.dispose);
      await tester.pumpWidget(MaterialApp(
        theme: buildPairzeeTheme(brightness),
        home: Scaffold(body: Builder(builder: (context) => TextButton(
          onPressed: () => unawaited(UpdateService.showUpdateSheet(
            context, _candidate, coordinator: coordinator,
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
