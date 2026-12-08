import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../core/growth.dart';
import '../../core/models.dart';
import '../../theme/pairzee_theme.dart';
import '../growth/same_brain_card.dart';
import '../notifications/notifications_sheet.dart';
import '../profile/mood_orb.dart';
import 'chat_sheet.dart';
import 'games_hub.dart';
import 'next_hangout_card.dart';
import 'resume_chess_card.dart';
import 'watch_tab.dart';
import 'whiteboard_tab.dart';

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
    _burstSub = widget.appState.onEmojiBurst.listen((raw) {
      if (!mounted) return;
      final id = '${raw['id'] ?? DateTime.now().microsecondsSinceEpoch}';
      final emoji = '${raw['emoji'] ?? '❤️'}';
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

    if (pair == null && (widget.appState.pairRefreshing || widget.appState.pairRefreshError != null)) {
      return Center(child: Padding(
        padding: const EdgeInsets.all(24),
        child: widget.appState.pairRefreshing
            ? const PairzeeDotLoader(label: 'Refreshing Pair Space')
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
            child: LiquidGlassCard(
            strong: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline_rounded, size: 44),
                const SizedBox(height: 12),
                Text('Your Pair Space is locked', style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 8),
                Text(
                  'Meet someone in Discover or accept a pair request from your notification bell to unlock your shared space.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: c.ink2),
                ),
                const SizedBox(height: 14),
                const Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    Chip(label: Text('🎮 Two-player games', style: TextStyle(fontSize: 12))),
                    Chip(label: Text('✏️ Drawing board', style: TextStyle(fontSize: 12))),
                    Chip(label: Text('🍿 Watch together', style: TextStyle(fontSize: 12))),
                    Chip(label: Text('💬 Chat and calls', style: TextStyle(fontSize: 12))),
                  ],
                ),
                const SizedBox(height: 16),
                PairzeeGradientButton(label: 'Find your pair', onPressed: () => widget.appState.setTab(0)),
                if (widget.appState.notifications.any((n) => n.type == 'pair_request')) ...[
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => showNotificationsSheet(context, widget.appState),
                    icon: const Icon(Icons.notifications_active_outlined, size: 18),
                    label: const Text('View incoming pair requests'),
                  ),
                ],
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
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          children: [
            NextHangoutCard(
              key: ValueKey(('hangout', me.id, pair.id)),
              appState: widget.appState,
              pairId: pair.id,
              userId: me.id,
            ),
            ResumeChessCard(
              key: ValueKey((me.id, pair.id, partner.id)),
              appState: widget.appState,
              pairId: pair.id,
              playerId: me.id,
              partnerId: partner.id,
              onResume: _resumeChess,
            ),
            LiquidGlassCard(
              strong: true,
              radius: 26,
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 78,
                        height: 44,
                        child: Stack(
                          children: [
                            Positioned(left: 0, child: AvatarBadge(name: me.name, photoUrl: me.photos.firstOrNull?.thumb, size: 42)),
                            Positioned(
                              left: 30,
                              child: AvatarBadge(
                                name: partner.name,
                                photoUrl: partner.photos.firstOrNull?.thumb,
                                size: 42,
                                isOnline: partner.isOnline,
                                showPresence: true,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${me.name.split(' ').first} & $partnerFirst',
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 17, fontWeight: FontWeight.w800),
                            ),
                            Text(
                              '${partner.isOnline ? 'Online now' : 'Offline'} · Day $daysTogether',
                              style: TextStyle(fontSize: 12, color: c.ink3),
                            ),
                          ],
                        ),
                      ),
                      PairzeeAccentIconButton(
                        tonal: true,
                        onPressed: () => widget.onStartCall('audio'),
                        icon: const Icon(Icons.call_rounded, size: 19),
                        tooltip: 'Voice call',
                      ),
                      const SizedBox(width: 4),
                      PairzeeAccentIconButton(
                        tonal: true,
                        onPressed: () => widget.onStartCall('video'),
                        icon: const Icon(Icons.videocam_rounded, size: 19),
                        tooltip: 'Video call',
                      ),
                      PopupMenuButton<String>(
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
                  if (moodLine != null) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        PartnerMoodOrb(mood: partner.mood),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            moodLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: c.ink2, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  // 3-column stats bar matching web PairSpace.tsx
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: c.glass2,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: c.edge),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            children: [
                              Text('Games', style: TextStyle(fontSize: 11, color: c.ink3, fontWeight: FontWeight.w600)),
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
                                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: c.ember),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Emoji burst quick bar + Open Chat button
                  Row(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: kEmojiBursts
                                .map(
                                  (e) => SpringTap(
                                    onTap: () => widget.appState.socket?.emit('emoji:send', {'emoji': e}),
                                    child: Container(
                                      margin: const EdgeInsets.only(right: 6),
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(color: c.glass2, borderRadius: BorderRadius.circular(99), border: Border.all(color: c.edge)),
                                      child: Text(e, style: const TextStyle(fontSize: 15)),
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          SizedBox(
                            width: 112,
                            child: PairzeeGradientButton(
                              height: 36,
                              icon: Icons.chat_bubble_rounded,
                              label: widget.appState.unreadChat > 0
                                  ? 'Chat'
                                  : (daysTogether <= 1 && pair.stats.games == 0 ? 'Say hi' : 'Chat'),
                              onPressed: _openChat,
                            ),
                          ),
                          if (widget.appState.unreadChat > 0)
                            const PositionedDirectional(
                              top: -3,
                              end: -2,
                              child: ChatUnreadDot(),
                            ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // 3-tab Pair Space selector matching web: Games, Draw, Watch
            SameBrainCard(
              key: ValueKey((me.id, pair.id)),
              load: widget.loadGrowth,
              submit: widget.submitGrowth,
            ),
            LiquidGlassCard(
              radius: 99,
              padding: const EdgeInsets.all(5),
              child: Row(
                children: [
                  for (final entry in [(0, 'Games'), (2, 'Draw'), (3, 'Watch')])
                    Expanded(
                      child: SpringTap(
                        onTap: () => widget.appState.setPairSubTab(entry.$1),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(99),
                            gradient: tabIdx == entry.$1 ? c.brandGrad : null,
                          ),
                          child: Text(
                            entry.$2,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: tabIdx == entry.$1 ? c.onAccent : c.ink2,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            SizedBox(key: _gamesAnchor),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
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
          ],
        ),

        // Floating Emoji Bursts
        ..._bursts.map(
          (b) => Positioned(
            right: 28,
            bottom: 92,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 1400),
              builder: (_, v, __) => Transform.translate(
                offset: Offset(-v * 20, -v * 180),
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
          border: Border.all(color: colors.glassSolid, width: 1),
        ),
        child: const SizedBox.square(dimension: 9),
      ),
    );
  }
}
