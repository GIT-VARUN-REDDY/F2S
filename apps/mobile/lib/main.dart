import 'package:flutter/material.dart';
import 'core/app_state.dart';
import 'features/auth/auth_screens.dart';
import 'features/calls/call_overlay.dart';
import 'features/discover/discover_screen.dart';
import 'features/notifications/notifications_sheet.dart';
import 'features/pair/pair_space_screen.dart';
import 'features/profile/profile_screen.dart';
import 'theme/pairzee_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  await state.boot();
  runApp(PairzeeApp(appState: state));
}

class PairzeeApp extends StatelessWidget {
  const PairzeeApp({super.key, required this.appState});
  final AppState appState;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appState,
      builder: (context, _) => MaterialApp(
        title: 'Pairzee',
        debugShowCheckedModeBanner: false,
        themeMode: appState.themeMode,
        theme: buildPairzeeTheme(Brightness.light),
        darkTheme: buildPairzeeTheme(Brightness.dark),
        home: LiquidBackdrop(
          child: _RootGate(appState: appState),
        ),
      ),
    );
  }
}

class _RootGate extends StatefulWidget {
  const _RootGate({required this.appState});
  final AppState appState;

  @override
  State<_RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<_RootGate> {
  final GlobalKey<CallOverlayState> _callKey = GlobalKey<CallOverlayState>();
  late final PageController _pageCtrl = PageController(initialPage: widget.appState.activeTab);
  int _lastTab = 0;

  @override
  void initState() {
    super.initState();
    _lastTab = widget.appState.activeTab;
    widget.appState.addListener(_onAppState);
  }

  void _onAppState() {
    final target = widget.appState.activeTab;
    if (target != _lastTab) {
      _lastTab = target;
      if (_pageCtrl.hasClients) {
        _pageCtrl.animateToPage(
          target,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  @override
  void dispose() {
    widget.appState.removeListener(_onAppState);
    _pageCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
                  Text('Build Verification Failed', style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 8),
                  Text(
                    'Please install the official Pairzee release from pairzee.',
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

    if (!widget.appState.booted) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(shape: BoxShape.circle, gradient: c.brandGrad),
                child: const Center(
                  child: Text('P', style: TextStyle(fontWeight: FontWeight.w800, color: Colors.white, fontSize: 30)),
                ),
              ),
              const SizedBox(height: 18),
              const ShimmerBox(width: 140, height: 14, radius: 99),
            ],
          ),
        ),
      );
    }

    final u = widget.appState.user;
    if (u == null) return AuthScreen(appState: widget.appState);
    if (!u.onboarded) return OnboardingScreen(appState: widget.appState);

    final tab = widget.appState.activeTab;

    return Stack(
      children: [
        Scaffold(
          backgroundColor: Colors.transparent,
          appBar: PreferredSize(
            preferredSize: const Size.fromHeight(66),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: LiquidGlassCard(
                  radius: 99,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  child: Row(
                    children: [
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(shape: BoxShape.circle, gradient: c.brandGrad),
                        child: const Center(
                          child: Text('P', style: TextStyle(fontWeight: FontWeight.w800, color: Colors.white, fontSize: 16)),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Text('Pairzee', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                      const Spacer(),
                      SpringTap(
                        onTap: () => widget.appState.setThemeMode(c.isDark ? ThemeMode.light : ThemeMode.dark),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Icon(c.isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded, size: 20, color: c.ink2),
                        ),
                      ),
                      const SizedBox(width: 4),
                      SpringTap(
                        onTap: () => showNotificationsSheet(context, widget.appState),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Icon(Icons.notifications_outlined, size: 22, color: c.ink),
                              if (widget.appState.unreadNotifs > 0)
                                Positioned(
                                  right: -5,
                                  top: -4,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    decoration: BoxDecoration(color: c.ember, borderRadius: BorderRadius.circular(99)),
                                    child: Text(
                                      '${widget.appState.unreadNotifs}',
                                      style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          body: PageView(
            controller: _pageCtrl,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              DiscoverScreen(appState: widget.appState),
              PairSpaceScreen(
                appState: widget.appState,
                onStartCall: (mode) => _callKey.currentState?.startCall(mode),
              ),
              ProfileScreen(appState: widget.appState),
            ],
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: LiquidGlassCard(
                radius: 99,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _NavPill(
                      icon: Icons.explore_rounded,
                      label: 'Discover',
                      active: tab == 0,
                      onTap: () => widget.appState.setTab(0),
                    ),
                    _NavPill(
                      icon: Icons.favorite_rounded,
                      label: 'Pair Space',
                      active: tab == 1,
                      dot: widget.appState.pair != null,
                      onTap: () => widget.appState.setTab(1),
                    ),
                    _NavPill(
                      icon: Icons.person_rounded,
                      label: 'Profile',
                      active: tab == 2,
                      onTap: () => widget.appState.setTab(2),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        CallOverlay(key: _callKey, appState: widget.appState),
      ],
    );
  }
}

class _NavPill extends StatelessWidget {
  const _NavPill({required this.icon, required this.label, required this.active, required this.onTap, this.dot = false});
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return SpringTap(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          gradient: active ? c.brandGrad : null,
          boxShadow: active
              ? [BoxShadow(color: c.ember.withValues(alpha: 0.30), blurRadius: 12, offset: const Offset(0, 4))]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 19, color: active ? Colors.white : c.ink3),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                color: active ? Colors.white : c.ink3,
              ),
            ),
            if (dot) ...[
              const SizedBox(width: 5),
              Container(width: 6, height: 6, decoration: BoxDecoration(shape: BoxShape.circle, color: active ? Colors.white : c.ok)),
            ],
          ],
        ),
      ),
    );
  }
}
