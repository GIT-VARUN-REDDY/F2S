import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../core/growth.dart';
import '../../core/models.dart';
import '../../theme/pairzee_artwork.dart';
import '../../theme/pairzee_theme.dart';
import '../growth/same_brain_card.dart';
import 'pending_pair_requests.dart';
import '../profile/mood_orb.dart';
import 'chat_sheet.dart';
import 'games_hub.dart';
import 'resume_chess_card.dart';
import 'spark_bar.dart';
import 'watch_tab.dart';
import 'whiteboard_tab.dart';
import 'pair_pill_preferences.dart';
import 'pair_surface.dart';

class PairSpaceScreen extends StatefulWidget {
  const PairSpaceScreen({
    super.key,
    required this.appState,
    required this.onStartCall,
    this.watchDocked = false,
    this.loadGrowth = ApiClient.growthStatus,
    this.submitGrowth = ApiClient.submitGrowthAnswer,
  });
  final AppState appState;
  final void Function(String mode) onStartCall;
  final bool watchDocked;
  final Future<GrowthStatus> Function() loadGrowth;
  final Future<GrowthStatus> Function(String, int, int) submitGrowth;

  @override
  State<PairSpaceScreen> createState() => _PairSpaceScreenState();
}

class _PairSpaceScreenState extends State<PairSpaceScreen> {
  final List<({String id, String emoji})> _bursts = [];
  StreamSubscription? _burstSub;
  final GlobalKey _gamesAnchor = GlobalKey();

  void _resumeChess() {
    widget.appState.setPairSubTab(0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.appState.pairSubTab != 0) return;
      final anchor = _gamesAnchor.currentContext;
      if (anchor != null) {
        unawaited(Scrollable.ensureVisible(
          anchor,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        ));
      }
    });
  }

  @override
  void initState() {
    super.initState();
    unawaited(PairPillPreferences.instance.ensureLoaded());
    _burstSub = widget.appState.onEmojiBurst.listen((raw) {
      if (!mounted) return;
      final id = '${raw['id'] ?? DateTime.now().microsecondsSinceEpoch}';
      final emoji = SparkPreferences.parse(raw['emoji']);
      if (emoji == null) return;
      setState(() => _bursts.add((id: id, emoji: emoji)));
      Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _bursts.removeWhere((b) => b.id == id));
      });
    });
  }

  @override
  void dispose() {
    _burstSub?.cancel();
    super.dispose();
  }

  Future<void> _openChat() async {
    final app = widget.appState;
    if (app.chatSheetOpen || app.pair == null) return;
    final scope = (app.user?.id, app.user?.pairId);
    app.setChatOpen(true);
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => ChatSheet(appState: app),
      );
    } finally {
      if (scope == (app.user?.id, app.user?.pairId)) app.setChatOpen(false);
    }
  }

  Future<void> _confirmBlock(String partnerId, String partnerName) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Block $partnerName?'),
        content: const Text("This ends your pair. You won't see each other in Discover again."),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: PairzeeColors.of(ctx).danger, foregroundColor: PairzeeColors.of(ctx).isDark ? PairzeeColors.dark.onAccent : Colors.white, backgroundBuilder: (_, __, child) => child!),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Block & end pair'),
          ),
        ],
      ),
    );
    if (yes == true) {
      await ApiClient.blockUser(partnerId);
      await ApiClient.unpair();
      await widget.appState.refreshSession();
    }
  }

  Future<void> _openReportPartner(String partnerId, String partnerName) async {
    String reason = kReportReasons.first.$1;
    final details = TextEditingController();
    final submit = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: StatefulBuilder(
          builder: (ctx, setS) => LiquidGlassCard(
            solid: true,
            radius: 28,
            margin: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Report $partnerName', style: Theme.of(ctx).textTheme.headlineMedium),
                RadioGroup<String>(
                  groupValue: reason,
                  onChanged: (v) {
                    if (v != null) setS(() => reason = v);
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: kReportReasons
                        .map((r) => RadioListTile<String>(dense: true, value: r.$1, title: Text(r.$2)))
                        .toList(),
                  ),
                ),
                TextField(controller: details, decoration: const InputDecoration(hintText: 'Optional details')),
                const SizedBox(height: 12),
                PairzeeGradientButton(label: 'Submit report', onPressed: () => Navigator.pop(ctx, true)),
              ],
            ),
          ),
        ),
      ),
    );
    if (submit == true) {
      await ApiClient.reportUser(partnerId, reason, details: details.text);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Report submitted.')));
      }
    }
    details.dispose();
  }

  Future<void> _confirmUnpair() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('End this pair?'),
        content: const Text('This closes your Pair Space and wipes chat history for both of you.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Unpair')),
        ],
      ),
    );
    if (yes == true) {
      await ApiClient.unpair();
      await widget.appState.refreshSession();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final me = widget.appState.user!;
    final pair = widget.appState.pair;

    if (pair == null &&
        (me.pairId != null ||
            widget.appState.pairRefreshing ||
            widget.appState.pairRefreshError != null)) {
      return Center(child: Padding(
        padding: const EdgeInsets.all(24),
        child: widget.appState.pairRefreshError == null || widget.appState.pairRefreshing
            ? const PairzeeDotLoader(label: 'Opening Pair Space')
            : Column(mainAxisSize: MainAxisSize.min, children: [
                Text(widget.appState.pairRefreshError!, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                OutlinedButton(onPressed: widget.appState.refreshPairSpace, child: const Text('Try again')),
              ]),
      ));
    }

    if (pair == null) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: SingleChildScrollView(
            child: PairFocalGlass(
            scene: PairGlassScene.identity,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const PairzeeArtwork(
                  key: ValueKey('locked-pair-space-artwork'),
                  asset: 'assets/art/pair-space.webp',
                  height: 144,
                  maxWidth: 300,
                  radius: 18,
                  fallback: Icons.lock_outline_rounded,
                ),
                const SizedBox(height: 12),
                Text('Your Pair Space is locked', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 8),
                Text(
                  'Meet someone in Discover or accept a pair request to unlock your shared space.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: c.ink2),
                ),
                const SizedBox(height: 14),
                const Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    Text('🎮 Two-player games', style: TextStyle(fontSize: 12)),
                    Text('✏️ Drawing board', style: TextStyle(fontSize: 12)),
                    Text('🍿 Watch together', style: TextStyle(fontSize: 12)),
                    Text('💬 Chat and calls', style: TextStyle(fontSize: 12)),
                  ],
                ),
                const SizedBox(height: 16),
                PairzeeGradientButton(label: 'Find your pair', onPressed: () => widget.appState.setTab(0)),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () => showPendingPairRequests(context, widget.appState),
                  icon: const Icon(Icons.inbox_outlined, size: 18),
                  label: const Text('View incoming pair requests'),
                ),
              ],
            ),
          ),
          ),
        ),
      );
    }

    if (widget.appState.pushChatRequested) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.appState.takePushChatRequest()) {
          unawaited(_openChat());
        }
      });
    }
    final partner = pair.partner;
    final partnerFirst = partner.name.split(' ').first;
    final partnerMood = moodForId(partner.mood);
    final moodLine = partnerMood == null
        ? null
        : kMoods.any((mood) => mood.id == partnerMood.id)
            ? '$partnerFirst is feeling ${partnerMood.label.toLowerCase()}'
            : '$partnerFirst: ${partnerMood.label}';
    final created = DateTime.tryParse(pair.createdAt);
    final daysTogether = created == null ? 1 : (DateTime.now().difference(created).inDays + 1).clamp(1, 99999);
    final streakText = (pair.stats.streakCount >= 2 && pair.stats.streakHolder != null)
        ? (pair.stats.streakHolder == me.id ? ' · 🔥 ${pair.stats.streakCount} streak' : ' · 🔥 $partnerFirst ${pair.stats.streakCount}')
        : '';
    final tabIdx = widget.appState.pairSubTab;

    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(30),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: c.isDark
                              ? const [Color(0xFF3F244C), Color(0xFF1B142C), Color(0xFF38223A)]
                              : const [Color(0xFFFFDDEB), Color(0xFFFFF4F9), Color(0xFFF2DFFA)],
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 9, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text('JUST THE TWO OF YOU',
                                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                  color: c.ink2, letterSpacing: 1.5, fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            ExcludeSemantics(
                              child: SizedBox(
                                width: (MediaQuery.sizeOf(context).width * .23)
                                    .clamp(70.0, 100.0).toDouble(),
                                height: 58,
                                child: Image.asset(
                                  'assets/art/pair-two-links.png',
                                  key: const ValueKey('pair-space-two-links-art'),
                                  fit: BoxFit.contain,
                                  alignment: Alignment.center,
                                  filterQuality: FilterQuality.medium,
                                ),
                              ),
                            ),
                            const SizedBox(width: 2),
                            PopupMenuButton<String>(
                              tooltip: 'Pair safety and options',
                              onSelected: (v) async {
                                if (v == 'report') await _openReportPartner(partner.id, partner.name);
                                if (v == 'block') await _confirmBlock(partner.id, partner.name);
                                if (v == 'unpair') await _confirmUnpair();
                              },
                              itemBuilder: (_) => [
                                PopupMenuItem(value: 'report', child: Text('Report $partnerFirst')),
                                PopupMenuItem(value: 'block', child: Text('Block $partnerFirst', style: TextStyle(color: c.danger))),
                                const PopupMenuDivider(),
                                const PopupMenuItem(value: 'unpair', child: Text('End pair')),
                              ],
                            ),
                          ],
                        ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: 83,
                              height: 53,
                              child: Stack(
                                children: [
                                  PositionedDirectional(start: 0, child: AvatarBadge(
                                    name: me.name, photoUrl: me.photos.firstOrNull?.thumb, size: 50)),
                                  PositionedDirectional(start: 31, child: AvatarBadge(
                                    name: partner.name, photoUrl: partner.photos.firstOrNull?.thumb,
                                    size: 50, isOnline: partner.isOnline, showPresence: true)),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Semantics(
                                    header: true,
                                    child: Text(
                                      '${me.name.split(' ').first} & $partnerFirst',
                                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                                        color: c.ink, fontWeight: FontWeight.w800, height: 1.08),
                                      maxLines: 2, overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '${partner.isOnline ? 'Online now' : 'Offline'} · Day $daysTogether',
                                    style: Theme.of(context).textTheme.labelMedium?.copyWith(color: c.ink2),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        ListenableBuilder(
                          listenable: PairPillPreferences.instance,
                          builder: (context, _) {
                            final palette = PairPillPreferences.instance.current
                                .forTheme(Theme.of(context).brightness);
                            return Column(
                              children: [
                                Row(
                                  children: [
                                    for (final (index, pill) in palette.actions.indexed) ...[
                                      if (index > 0) const SizedBox(width: 6),
                                      Expanded(
                                        key: ValueKey(pill),
                                        child: PairCanvasAction(
                                          icon: pill.icon,
                                          label: pill.label,
                                          tint: palette.of(pill),
                                          primary: pill == PairPill.chat,
                                          unread: pill == PairPill.chat &&
                                              widget.appState.unreadChat > 0,
                                          onTap: switch (pill) {
                                            PairPill.voice => () => widget.onStartCall('audio'),
                                            PairPill.video => () => widget.onStartCall('video'),
                                            _ => _openChat,
                                          },
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 12),
                                PairActivityTabs(
                                  selected: tabIdx,
                                  onSelected: widget.appState.setPairSubTab,
                                  palette: palette,
                                ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            SameBrainCard(
              key: ValueKey((me.id, pair.id)),
              load: widget.loadGrowth,
              submit: widget.submitGrowth,
            ),
            ResumeChessCard(
              key: ValueKey((me.id, pair.id, partner.id)),
              appState: widget.appState,
              pairId: pair.id,
              playerId: me.id,
              partnerId: partner.id,
              onResume: _resumeChess,
            ),
            SizedBox(key: _gamesAnchor),
            AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 210),
              reverseDuration: Duration.zero,
              switchInCurve: const Cubic(0.22, 1, 0.36, 1),
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: Tween<double>(begin: 0.35, end: 1).animate(anim),
                child: SlideTransition(
                  position: Tween<Offset>(begin: const Offset(0, 0.014), end: Offset.zero).animate(anim),
                  child: child,
                ),
              ),
              child: KeyedSubtree(
                key: ValueKey(tabIdx),
                child: tabIdx == 0
                    ? GamesHub(appState: widget.appState)
                    : tabIdx == 2
                        ? WhiteboardTab(appState: widget.appState)
                        : widget.watchDocked
                            ? const WatchControlsSlot()
                            : WatchTab(appState: widget.appState),
              ),
            ),
            const SizedBox(height: 14),
            if (moodLine != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  children: [
                    PartnerMoodOrb(mood: partner.mood),
                    const SizedBox(width: 8),
                    Flexible(child: Text(moodLine, style: TextStyle(color: c.ink2))),
                  ],
                ),
              ),
            PairzeeSparkBar(
              userId: widget.appState.user?.id,
              onSend: (emoji) => widget.appState.socket?.emit(
                'emoji:send', {'emoji': emoji},
              ),
            ),
            const SizedBox(height: 14),
            Semantics(
              header: true,
              child: const Padding(
                padding: EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Text('Your shared stats'),
              ),
            ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: c.glass2,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            children: [
                              Text('Played', style: TextStyle(fontSize: 11, color: c.ink3, fontWeight: FontWeight.w600)),
                              const SizedBox(height: 2),
                              Text('${pair.stats.games}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Text('Wins', style: TextStyle(fontSize: 11, color: c.ink3, fontWeight: FontWeight.w600)),
                              const SizedBox(height: 2),
                              Text('${pair.stats.myWins} – ${pair.stats.partnerWins}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Text('Streak', style: TextStyle(fontSize: 11, color: c.ink3, fontWeight: FontWeight.w600)),
                              const SizedBox(height: 2),
                              Text(
                                streakText.isEmpty ? 'None' : streakText.replaceFirst(' · ', ''),
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800,
                                  color: streakText.isEmpty ? c.ink2 : c.ink),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
            const SizedBox(height: 12),
          ],
        ),

        // Floating Emoji Bursts
        ..._bursts.map(
          (b) => Positioned(
            right: 28,
            bottom: 92,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? const Duration(milliseconds: 400)
                  : const Duration(milliseconds: 1400),
              builder: (_, v, __) => Transform.translate(
                offset: MediaQuery.disableAnimationsOf(context) ? Offset.zero : Offset(-v * 20, -v * 180),
                child: Opacity(opacity: (1 - v).clamp(0.0, 1.0), child: Text(b.emoji, style: const TextStyle(fontSize: 34))),
              ),
            ),
          ),
        ),

      ],
    );
  }
}

/// A single visual indicator, announced without relying on its color.
class PairCanvasAction extends StatelessWidget {
  const PairCanvasAction({
    super.key,
    required this.icon, required this.label, required this.onTap,
    this.primary = false, this.unread = false,
    this.tint = const PairPillTint(),
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary, unread;
  final PairPillTint tint;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final edited = tint.background != null || tint.label != null;
    final fill = tint.background ?? (primary ? c.brandGrad.colors.first : c.glass2)
        .withValues(alpha: 1);
    final defaultInk = primary ? c.onAccent : c.ink;
    final color = edited ? tint.readableLabel(defaultInk, defaultBackground: fill)
        : defaultInk;
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(15),
          color: edited ? fill : (primary ? null : c.glass2),
          gradient: !edited && primary ? c.brandGrad : null,
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(15),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 7),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Icon(icon, size: 20, color: color),
                      if (unread) const PositionedDirectional(
                        end: -5, top: -2, child: ChatUnreadDot(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(label, textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: color, fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ChatUnreadDot extends StatelessWidget {
  const ChatUnreadDot({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = PairzeeColors.of(context);
    return Semantics(
      container: true,
      label: 'Unread chat',
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: colors.isDark ? const Color(0xFFFFA8D7) : const Color(0xFFB61E68),
        ),
        child: const SizedBox.square(dimension: 9),
      ),
    );
  }
}
