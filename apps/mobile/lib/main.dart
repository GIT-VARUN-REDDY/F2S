import 'dart:async';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'core/api_client.dart';
import 'core/app_state.dart';
import 'core/update_service.dart';
import 'features/auth/auth_screens.dart';
import 'features/calls/call_overlay.dart';
import 'features/calls/call_alert_access.dart';
import 'features/discover/discover_screen.dart';
import 'features/discover/mutual_likes_banner.dart';
import 'features/notifications/notifications_sheet.dart';
import 'features/pair/pair_space_screen.dart';
import 'features/pair/partner_activity_notch.dart';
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

// A transparent header keeps the full-bleed Pair Space surface unobstructed.
const double _headerHeight = 72;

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
    final c = PairzeeColors.of(context);
    final u = appState.user!;
    final paired = u.pairId != null || appState.pair != null;
    final tab = paired && appState.activeTab == 0 ? 1 : appState.activeTab;
    if (tab != 2) _lastMainTab = tab;
    void closeSettings() => appState.setTab(paired ? 1 : _lastMainTab);
    final navIndex = tab == 2
        ? 2
        : (tab == 1 &&
              (!paired || appState.pairHangoutOpen || appState.pairSubTab != 0))
        ? 1
        : 0;
    void selectDestination(int destination) {
      if (destination == navIndex) return;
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
        Scaffold(
          backgroundColor: Colors.transparent,
          appBar: _watchFullscreen
              ? null
              : PreferredSize(
                  preferredSize: const Size.fromHeight(_headerHeight),
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 6, 14, 6),
                      child: Row(
                        key: const ValueKey('shell-top-header'),
                        children: [
                          if (tab == 2)
                            IconButton(
                              tooltip: 'Back from Settings',
                              onPressed: closeSettings,
                              icon: const Icon(Icons.arrow_back_rounded),
                            ),
                          const Expanded(
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerStart,
                                child: PairzeeLogo(
                                  key: ValueKey('navbar-brand'),
                                  height: 34,
                                  wordGap: 5,
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: appState.unreadNotifs == 0
                                ? 'Notifications'
                                : 'Notifications, ${appState.unreadNotifs} unread',
                            onPressed: () =>
                                showNotificationsSheet(context, appState),
                            icon: Badge(
                              isLabelVisible: appState.unreadNotifs > 0,
                              backgroundColor: c.ember,
                              textColor: c.foregroundOn(c.ember),
                              label: Text(
                                appState.unreadNotifs > 99
                                    ? '99+'
                                    : '${appState.unreadNotifs}',
                              ),
                              child: Icon(
                                Icons.notifications_outlined,
                                size: 25,
                                color: c.ink,
                              ),
                            ),
                          ),
                          const SizedBox(width: 2),
                          PopupMenuButton<String>(
                            tooltip: 'Account options',
                            offset: const Offset(0, 48),
                            color: c.glassSolid,
                            surfaceTintColor: Colors.transparent,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(22),
                            ),
                            onSelected: (v) async {
                              if (v == 'settings') {
                                appState.setTab(2);
                              } else if (v == 'primary') {
                                appState.setTab(tab == 0 ? 1 : 0);
                              } else if (v == 'appearance') {
                                appState.setThemeMode(
                                  c.isDark ? ThemeMode.light : ThemeMode.dark,
                                );
                              } else if (v == 'dnd') {
                                try {
                                  final next = await ApiClient.setSettings(
                                    dnd: !u.dnd,
                                  );
                                  if (appState.user?.id == u.id) {
                                    appState.setUser(next);
                                  }
                                } on ApiError catch (error) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(error.message)),
                                    );
                                  }
                                }
                              } else if (v == 'logout') {
                                await appState.logout();
                              }
                            },
                            itemBuilder: (_) => [
                              if (!paired && tab != 2)
                                PopupMenuItem(
                                  value: 'primary',
                                  child: Row(
                                    children: [
                                      Icon(
                                        tab == 0
                                            ? Icons.link
                                            : Icons.explore_outlined,
                                        size: 18,
                                        color: c.ink2,
                                      ),
                                      const SizedBox(width: 10),
                                      Text(
                                        tab == 0 ? 'Pair Space' : 'Discover',
                                      ),
                                    ],
                                  ),
                                ),
                              PopupMenuItem(
                                value: 'appearance',
                                child: Text(
                                  c.isDark
                                      ? 'Use light theme'
                                      : 'Use dark theme',
                                ),
                              ),
                              PopupMenuItem(
                                value: 'dnd',
                                child: Row(
                                  children: [
                                    Icon(
                                      u.dnd
                                          ? Icons.notifications_active_outlined
                                          : Icons.do_not_disturb_on_outlined,
                                      size: 18,
                                      color: c.ink2,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      u.dnd
                                          ? 'Turn off Do Not Disturb'
                                          : 'Do Not Disturb',
                                      style: TextStyle(
                                        color: c.ink,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              PopupMenuDivider(height: 8),
                              PopupMenuItem(
                                value: 'settings',
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.settings_outlined,
                                      size: 18,
                                      color: c.ink2,
                                    ),
                                    const SizedBox(width: 10),
                                    const Text('Settings'),
                                  ],
                                ),
                              ),
                              PopupMenuItem(
                                value: 'logout',
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.logout_rounded,
                                      size: 18,
                                      color: c.danger,
                                    ),
                                    const SizedBox(width: 10),
                                    Text(
                                      'Sign out',
                                      style: TextStyle(
                                        color: c.danger,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            child: SizedBox.square(
                              dimension: 48,
                              child: Center(
                                child: AvatarBadge(
                                  name: u.name,
                                  photoUrl: u.photos.firstOrNull?.thumb,
                                  size: 40,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
          bottomNavigationBar: _watchFullscreen
              ? null
              : PairzeeBottomNav(
                  selected: navIndex,
                  onSelected: selectDestination,
                ),
          body: SafeArea(
            top: false,
            bottom: false,
            left: false,
            right: false,
            child: Column(
              children: [
                Visibility(
                  visible: !_watchFullscreen,
                  child: const CallAlertAccess(),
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
                            onStartCall: (mode) =>
                                callKey.currentState?.startCall(mode),
                          ),
                          2 => ProfileScreen(appState: appState),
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
        if (!_watchFullscreen)
          Positioned(
            left: 12,
            right: 12,
            top: MediaQuery.paddingOf(context).top + _headerHeight,
            child: PartnerActivityNotch(
              appState: appState,
              obscured: _callObscuresWatch,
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
      child: shell,
    );
  }
}
