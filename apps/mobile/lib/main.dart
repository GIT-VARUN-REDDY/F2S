import 'dart:async';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'core/api_client.dart';
import 'core/app_state.dart';
import 'core/update_service.dart';
import 'features/auth/auth_screens.dart';
import 'features/calls/call_overlay.dart';
import 'features/calls/call_alert_access.dart';
import 'features/discover/discover_screen.dart';
import 'features/discover/mutual_likes_banner.dart';
import 'features/notifications/notifications_sheet.dart';
import 'features/notifications/home_notification_button.dart';
import 'features/pair/pair_space_screen.dart';
import 'features/pair/pair_surface.dart';
import 'features/pair/watch_tab.dart';
import 'features/profile/profile_photo_gate.dart';
import 'features/profile/profile_screen.dart';
import 'features/shell/pairzee_opening_screen.dart';
import 'features/shell/pairzee_bottom_nav.dart';
import 'theme/pairzee_theme.dart';
import 'theme/appearance_colors.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  runApp(PairzeeApp(appState: state));
  WidgetsBinding.instance.addPostFrameCallback((_) {
    state.boot();
  });
}

class PairzeeApp extends StatefulWidget {
  const PairzeeApp({
    super.key,
    required this.appState,
    this.checkForUpdates = true,
  });
  final AppState appState;
  final bool checkForUpdates;

  @override
  State<PairzeeApp> createState() => _PairzeeAppState();
}

class _PairzeeAppState extends State<PairzeeApp> {
  late ThemeData _lightTheme;
  late ThemeData _darkTheme;
  late PairzeeAppearance _appearance;
  late ThemeMode _themeMode;

  void _buildAppearanceThemes(PairzeeAppearance value) {
    _appearance = value;
    _lightTheme = buildPairzeeTheme(Brightness.light, appearance: value.light);
    _darkTheme = buildPairzeeTheme(Brightness.dark, appearance: value.dark);
  }

  @override
  void initState() {
    super.initState();
    _themeMode = widget.appState.themeMode;
    _buildAppearanceThemes(widget.appState.appearance);
    widget.appState.addListener(_updateTheme);
  }

  @override
  void didUpdateWidget(covariant PairzeeApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.appState == widget.appState) return;
    oldWidget.appState.removeListener(_updateTheme);
    _themeMode = widget.appState.themeMode;
    _buildAppearanceThemes(widget.appState.appearance);
    widget.appState.addListener(_updateTheme);
  }

  void _updateTheme() {
    final next = widget.appState.themeMode;
    final appearance = widget.appState.appearance;
    if (_themeMode == next && _appearance == appearance) return;
    setState(() {
      _themeMode = next;
      if (_appearance != appearance) _buildAppearanceThemes(appearance);
    });
  }

  @override
  void dispose() {
    widget.appState.removeListener(_updateTheme);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return MaterialApp(
      themeAnimationDuration: reduce
          ? Duration.zero
          : const Duration(milliseconds: 210),
      title: 'Pairzee',
      navigatorKey: widget.checkForUpdates && kReleaseMode
          ? UpdateService.navigatorKey
          : null,
      scaffoldMessengerKey: widget.checkForUpdates
          ? UpdateService.messengerKey
          : null,
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: _lightTheme,
      darkTheme: _darkTheme,
      builder: (context, navigator) => PairzeeWatchLayer(
        child: widget.checkForUpdates && kReleaseMode
            ? UpdateService.statusHost(navigator ?? const SizedBox.shrink())
            : navigator ?? const SizedBox.shrink(),
      ),
      home: LiquidBackdrop(
        child: _RootGate(
          appState: widget.appState,
          checkForUpdates: widget.checkForUpdates,
        ),
      ),
    );
  }
}

class _RootGate extends StatefulWidget {
  const _RootGate({required this.appState, required this.checkForUpdates});
  final AppState appState;
  final bool checkForUpdates;

  @override
  State<_RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<_RootGate> {
  final GlobalKey<CallOverlayState> _callKey = GlobalKey<CallOverlayState>();
  Timer? _updateTimer;
  Timer? _openingMotionTimer;
  bool _openingMotionPending = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    if (!widget.appState.booted) {
      _openingMotionPending = true;
      _openingMotionTimer = Timer(PairzeeOpeningScreen.motionDuration, () {
        if (mounted) setState(() => _openingMotionPending = false);
      });
    }
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(widget.appState.onResume()),
    );
    if (widget.checkForUpdates) {
      _updateTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) UpdateService.checkAndPrompt(context);
      });
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _updateTimer?.cancel();
    _openingMotionTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.appState,
      builder: (context, _) {
        final c = PairzeeColors.of(context);
        final sec = widget.appState.securityReport;
        if (sec != null && !sec.passed) {
          return Scaffold(
            backgroundColor: Colors.transparent,
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: LiquidGlassCard(
                  solid: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.security_rounded, color: c.danger, size: 46),
                      const SizedBox(height: 12),
                      Text(
                        'Build Verification Failed',
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Please install the official Pairzee release.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: c.ink2),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        final u = widget.appState.user;
        final Widget screen;
        if (!widget.appState.booted ||
            (_openingMotionPending &&
                !MediaQuery.disableAnimationsOf(context)) ||
            (u == null && widget.appState.recoveringSession)) {
          screen = const PairzeeOpeningScreen(key: ValueKey('splash'));
        } else if (widget.appState.sessionError case final message?) {
          screen = Scaffold(
            backgroundColor: Colors.transparent,
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: LiquidGlassCard(
                      solid: true,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Icon(Icons.cloud_off_outlined, size: 36),
                          const SizedBox(height: 12),
                          Text(
                            'Connection interrupted',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          Text(message, textAlign: TextAlign.center),
                          const SizedBox(height: 18),
                          PairzeeGradientButton(
                            label: 'Try again',
                            onPressed: () => ApiClient.hasSession
                                ? widget.appState.refreshSession()
                                : widget.appState.boot(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        } else if (u == null) {
          screen = KeyedSubtree(
            key: const ValueKey('auth'),
            child: AuthScreen(appState: widget.appState),
          );
        } else if (!u.onboarded) {
          screen = KeyedSubtree(
            key: const ValueKey('onboard'),
            child: OnboardingScreen(appState: widget.appState),
          );
        } else if (u.profilePhotoRequired) {
          screen = ProfilePhotoGate(
            key: ValueKey(('photo-repair', u.id)),
            appState: widget.appState,
          );
        } else {
          if (widget.appState.pushNotificationsRequested) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted &&
                  widget.appState.user?.onboarded == true &&
                  widget.appState.takePushNotificationsRequest()) {
                showNotificationsSheet(context, widget.appState);
              }
            });
          }
          screen = KeyedSubtree(
            key: ValueKey(('shell', u.id)),
            child: _MainShell(appState: widget.appState, callKey: _callKey),
          );
        }

        // Never hold an outgoing signed-in screen after its user is cleared.
        return screen;
      },
    );
  }
}

class _MainShell extends StatefulWidget {
  const _MainShell({required this.appState, required this.callKey});
  final AppState appState;
  final GlobalKey<CallOverlayState> callKey;

  @override
  State<_MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<_MainShell> {
  final _callObscuresWatch = ValueNotifier<bool>(false);
  final _nativeCallPip = ValueNotifier<bool>(false);
  bool _watchFullscreen = false;
  int _lastMainTab = 0;
  final _profileKey = GlobalKey<ProfileScreenState>();

  @override
  void dispose() {
    _callObscuresWatch.dispose();
    _nativeCallPip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final appState = widget.appState;
    final callKey = widget.callKey;
    final u = appState.user!;
    final paired = u.pairId != null || appState.pair != null;
    final tab = paired && appState.activeTab == 0 ? 1 : appState.activeTab;
    if (tab != 2) _lastMainTab = tab;
    void closeSettings() {
      if (_profileKey.currentState?.backToOverview() ?? false) return;
      appState.setTab(paired ? 1 : _lastMainTab);
    }
    final navIndex = tab == 2
        ? 2
        : (tab == 1 &&
              (!paired || appState.pairHangoutOpen || appState.pairSubTab != 0))
        ? 1
        : 0;
    void selectDestination(int destination) {
      if (destination == navIndex) {
        if (destination == 2) _profileKey.currentState?.backToOverview();
        return;
      }
      if (destination == 2) {
        appState.setTab(2);
      } else if (destination == 0) {
        if (paired) appState.returnToPairHome();
        appState.setTab(paired ? 1 : 0);
      } else {
        if (paired && !appState.pairHangoutOpen) {
          appState.setPairSubTab(0);
        }
        appState.setTab(1);
      }
    }

    final shell = Stack(
      children: [
        const Positioned.fill(child: PairSpaceGlassBackdrop()),
        Scaffold(
          backgroundColor: Colors.transparent,
          bottomNavigationBar: _watchFullscreen
              ? null
              : PairzeeBottomNav(
                  selected: navIndex,
                  onSelected: selectDestination,
                ),
          body: SafeArea(
            top: !_watchFullscreen,
            bottom: false,
            left: false,
            right: false,
            child: Column(
              children: [
                Visibility(
                  visible: !_watchFullscreen,
                  child: const CallAlertAccess(),
                ),
                if (!_watchFullscreen && navIndex == 0 &&
                    (tab == 0 || appState.pair == null))
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
                      child: HomeNotificationButton(appState: appState),
                    ),
                  ),
                Expanded(
                  child: WatchNavigationHost(
                    appState: appState,
                    obscuresWatch: _callObscuresWatch,
                    nativePip: _nativeCallPip,
                    onFullscreenChanged: (expanded) {
                      if (mounted && expanded != _watchFullscreen) {
                        setState(() => _watchFullscreen = expanded);
                      }
                    },
                    page: AnimatedSwitcher(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 320),
                      reverseDuration: Duration.zero,
                      layoutBuilder: (active, _) =>
                          active ?? const SizedBox.shrink(),
                      switchInCurve: const Cubic(0.22, 1, 0.36, 1),
                      transitionBuilder: (child, anim) => FadeTransition(
                        opacity: Tween<double>(
                          begin: 0.90,
                          end: 1,
                        ).animate(anim),
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.014),
                            end: Offset.zero,
                          ).animate(anim),
                          child: child,
                        ),
                      ),
                      child: KeyedSubtree(
                        key: ValueKey<int>(tab),
                        child: switch (tab) {
                          1 => PairSpaceScreen(
                            appState: appState,
                            watchDocked: true,
                            bottomNavigation: true,
                            showHomeNotifications: navIndex == 0,
                            shellBackdrop: true,
                            onStartCall: (mode) =>
                                callKey.currentState?.startCall(mode),
                          ),
                          2 => ProfileScreen(key: _profileKey, appState: appState),
                          _ => DiscoverScreen(
                            appState: appState,
                            mutualLikesBanner:
                                u.pairId == null && appState.pair == null
                                ? MutualLikesBanner(
                                    key: ValueKey('mutual-like-${u.id}'),
                                    load: ApiClient.mutualLikeSuggestions,
                                    refreshHints: ApiClient.mutualLikeHints,
                                    requestPair: (id) async {
                                      final response =
                                          await ApiClient.sendPairRequest(
                                            id,
                                            mutualLikeOnly: true,
                                          );
                                      final paired = response['paired'] == true;
                                      if (paired) {
                                        await appState.refreshSession();
                                      }
                                      return paired;
                                    },
                                  )
                                : null,
                          ),
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        CallOverlay(
          key: callKey,
          appState: appState,
          obscuresWatch: _callObscuresWatch,
          nativePictureInPicture: _nativeCallPip,
        ),
      ],
    );
    return PopScope(
      canPop: tab != 2,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && tab == 2 && !_callObscuresWatch.value) closeSettings();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Theme.of(context).brightness == Brightness.dark
              ? Brightness.light : Brightness.dark,
          statusBarBrightness: Theme.of(context).brightness,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: Theme.of(context).brightness == Brightness.dark
              ? Brightness.light : Brightness.dark,
          systemNavigationBarContrastEnforced: false,
          systemStatusBarContrastEnforced: false,
        ),
        child: shell,
      ),
    );
  }
}
