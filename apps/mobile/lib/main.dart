import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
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
                  Text('Security Integrity Failed', style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 8),
                  Text(
                    'This build failed release certificate verification or has debugging attached. Install the official signed Pairzee release APK.',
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
      return const Scaffold(backgroundColor: Colors.transparent, body: Center(child: CircularProgressIndicator()));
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
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(shape: BoxShape.circle, gradient: c.brandGrad),
                        child: Center(
                          child: Text('P', style: GoogleFonts.bricolageGrotesque(fontWeight: FontWeight.w800, color: c.onAccent, fontSize: 15)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text('Pairzee', style: GoogleFonts.bricolageGrotesque(fontWeight: FontWeight.w800, fontSize: 18)),
                      const Spacer(),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => widget.appState.setThemeMode(c.isDark ? ThemeMode.light : ThemeMode.dark),
                        icon: Icon(c.isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded, size: 20),
                      ),
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => showNotificationsSheet(context, widget.appState),
                            icon: const Icon(Icons.notifications_outlined, size: 22),
                          ),
                          if (widget.appState.unreadNotifs > 0)
                            Positioned(
                              right: 4,
                              top: 4,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                decoration: BoxDecoration(color: c.ember, borderRadius: BorderRadius.circular(99)),
                                child: Text('${widget.appState.unreadNotifs}', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          body: IndexedStack(
            index: tab,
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
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _NavPill(
                      icon: Icons.explore_outlined,
                      label: 'Discover',
                      active: tab == 0,
                      onTap: () => widget.appState.setTab(0),
                    ),
                    _NavPill(
                      icon: Icons.favorite_outline_rounded,
                      label: 'Pair Space',
                      active: tab == 1,
                      dot: widget.appState.pair != null,
                      onTap: () => widget.appState.setTab(1),
                    ),
                    _NavPill(
                      icon: Icons.person_outline_rounded,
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
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          color: active ? c.glass3 : Colors.transparent,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: active ? c.ink : c.ink3),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(fontSize: 13, fontWeight: active ? FontWeight.w700 : FontWeight.w500, color: active ? c.ink : c.ink3)),
            if (dot) ...[
              const SizedBox(width: 5),
              Container(width: 6, height: 6, decoration: BoxDecoration(shape: BoxShape.circle, color: c.ok)),
            ],
          ],
        ),
      ),
    );
  }
}
