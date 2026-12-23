import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderFlex;
import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../core/growth.dart';
import '../../core/models.dart';
import '../../theme/pairzee_artwork.dart';
import '../../theme/pairzee_theme.dart';
import '../growth/same_brain_card.dart';
import '../notifications/home_notification_button.dart';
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
import 'vibe_together.dart';
import 'your_turn/your_turn_card.dart';

class PairSpaceScreen extends StatefulWidget {
  const PairSpaceScreen({
    super.key,
    required this.appState,
    required this.onStartCall,
    this.watchDocked = false,
    this.bottomNavigation = false,
    this.showHomeNotifications = false,
    this.shellBackdrop = false,
    this.ourWorldEnabled = const bool.fromEnvironment(
      'PAIRZEE_OUR_WORLD_PREVIEW',
    ),
    this.yourTurnBuilder,
    this.loadGrowth = ApiClient.growthStatus,
    this.submitGrowth = ApiClient.submitGrowthAnswer,
  });
  final AppState appState;
  final void Function(String mode) onStartCall;
  final bool watchDocked;
  final bool bottomNavigation;
  final bool showHomeNotifications;
  final bool shellBackdrop;
  final bool ourWorldEnabled;
  final Widget Function(BuildContext, AppState)? yourTurnBuilder;
  final Future<GrowthStatus> Function() loadGrowth;
  final Future<GrowthStatus> Function(String, int, int) submitGrowth;

  @override
  State<PairSpaceScreen> createState() => _PairSpaceScreenState();
}

class _PairSpaceScreenState extends State<PairSpaceScreen> {
  final List<({String id, String emoji})> _bursts = [];
  StreamSubscription? _burstSub;
  bool _holdingSpark = false;
  bool? _lastHangout;
  final GlobalKey _gamesAnchor = GlobalKey();
  final ScrollController _pairScroll = ScrollController();

  void _returnToWorld() {
    widget.appState.returnToPairHome();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pairScroll.hasClients) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        _pairScroll.jumpTo(0);
      } else {
        unawaited(_pairScroll.animateTo(0,
          duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic));
      }
    });
  }

  void _openActivity(int tab) {
    widget.appState.setPairSubTab(tab);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.appState.pairSubTab != tab) return;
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

  void _resumeChess() => _openActivity(0);

  Future<void> _openVibe(VibeActivity activity) async {
    switch (activity) {
      case VibeActivity.games:
        _openActivity(0);
      case VibeActivity.draw:
        _openActivity(2);
      case VibeActivity.watch:
        _openActivity(3);
      case VibeActivity.chat:
        await _openChat();
      case VibeActivity.call:
        final app = widget.appState;
        final pairId = app.pair?.id;
        final mode = await showModalBottomSheet<String>(
          context: context,
          backgroundColor: Colors.transparent,
          builder: (sheetContext) => SafeArea(
            top: false,
            child: LiquidGlassCard(
              solid: true,
              margin: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Spend time on a call',
                    style: Theme.of(sheetContext).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.pop(sheetContext, 'audio'),
                    icon: const Icon(Icons.call_outlined),
                    label: const Text('Start a voice call'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.pop(sheetContext, 'video'),
                    icon: const Icon(Icons.videocam_outlined),
                    label: const Text('Start a video call'),
                  ),
                ],
              ),
            ),
          ),
        );
        if (mounted && mode != null && pairId != null && app.pair?.id == pairId) {
          widget.onStartCall(mode);
        }
    }
  }

  @override
  void initState() {
    super.initState();
    _burstSub = widget.appState.onEmojiBurst.listen((raw) {
      if (!mounted) return;
      if (_holdingSpark && raw['from'] == widget.appState.user?.id) return;
      final id = '${raw['id'] ?? DateTime.now().microsecondsSinceEpoch}';
      final emoji = SparkPreferences.parse(raw['emoji']);
      if (emoji == null) return;
      setState(() {
        if (_bursts.length >= 24) _bursts.removeAt(0);
        _bursts.add((id: id, emoji: emoji));
      });
      Timer(const Duration(seconds: 2), () {
        if (mounted) setState(() => _bursts.removeWhere((b) => b.id == id));
      });
    });
  }

  @override
  void dispose() {
    _burstSub?.cancel();
    _pairScroll.dispose();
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
            style: FilledButton.styleFrom(backgroundColor: PairzeeColors.of(ctx).danger, foregroundColor: PairzeeColors.of(ctx).onDanger, backgroundBuilder: (_, __, child) => child!),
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
    final inHangout = !widget.ourWorldEnabled ||
        widget.appState.pairHangoutOpen || tabIdx != 0;
    // Bottom-tab changes keep the single Watch host alive, but start each
    // destination at its own top rather than inheriting a deep scroll offset.
    if (widget.bottomNavigation && _lastHangout != inHangout) {
      _lastHangout = inHangout;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pairScroll.hasClients) _pairScroll.jumpTo(0);
      });
    }
    // Watch owns its fullscreen/mini-player Back behavior. For the other
    // Hangout activities, Android Back returns to the private home.
    final backToHome = widget.ourWorldEnabled && inHangout && tabIdx != 3;
    Widget pairOptions(Color iconColor) => PopupMenuButton<String>(
                      tooltip: 'Pair safety and options',
                      icon: Icon(Icons.more_horiz_rounded, color: iconColor),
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
                    );

    Widget socialFooter({double roomy = 0}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
            SameBrainCard(
              key: ValueKey((me.id, pair.id)),
              load: widget.loadGrowth,
              submit: widget.submitGrowth,
            ),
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
              key: ValueKey((me.id, pair.id, 'spark-bar')),
              roomy: roomy.clamp(0.0, 1.8).toDouble(),
              userId: widget.appState.user?.id,
              canSend: widget.appState.socketConnected && widget.appState.socket?.connected == true,
              onHoldChanged: (holding) => _holdingSpark = holding,
              onSend: (emoji) {
                final app = widget.appState;
                if (app.user?.id != me.id || app.pair?.id != pair.id ||
                    !app.socketConnected || app.socket?.connected != true) {
                  return;
                }
                app.socket!.emit('emoji:send', {'emoji': emoji});
              },
            ),
      ],
    );

    return PopScope(
      canPop: !backToHome,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && backToHome) _returnToWorld();
      },
      child: Stack(
      children: [
        if (!widget.shellBackdrop)
          const Positioned.fill(child: PairSpaceGlassBackdrop()),
        LayoutBuilder(builder: (context, viewport) {
          final worldHome = widget.ourWorldEnabled && !inHangout;
          final verticalPadding = worldHome ? 20.0 : 32.0;
          final available = viewport.hasBoundedHeight
              ? (viewport.maxHeight - verticalPadding).clamp(0.0, double.infinity).toDouble()
              : 0.0;
          return ListView(
          controller: _pairScroll,
          padding: EdgeInsets.fromLTRB(16, 8, 16, worldHome ? 12 : 24),
          children: [
            if (!widget.ourWorldEnabled) ...[
            DecoratedBox(
              decoration: pairCinematicGlass(c, radius: 24),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(12, 11, 1, 11),
                child: Row(
                  children: [
                    const SizedBox(width: 2),
                    SizedBox(
                      width: 120,
                      height: 70,
                      child: Stack(
                        children: [
                          PositionedDirectional(
                            start: 49,
                            child: _CinematicAvatar(
                              name: partner.name,
                              photo: partner.photos.firstOrNull?.thumb,
                            ),
                          ),
                          PositionedDirectional(
                            start: 0,
                            child: _CinematicAvatar(
                              name: me.name,
                              photo: me.photos.firstOrNull?.thumb,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(header: true, child: Text(
                          '${me.name.split(' ').first} & $partnerFirst',
                          key: const ValueKey('pair-cinematic-title'),
                          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            color: c.ink, fontSize: 21, height: 1.1,
                            fontWeight: FontWeight.w800,
                          ),
                          maxLines: 2, overflow: TextOverflow.ellipsis,
                        )),
                        const SizedBox(height: 4),
                        Text('${partner.isOnline ? 'Online now' : 'Offline'} · Day $daysTogether',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: c.ink2)),
                      ],
                    )),
                    pairOptions(c.ink2),
                    if (widget.showHomeNotifications)
                      HomeNotificationButton(appState: widget.appState),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 7),
            Row(children: [
              for (final (index, pill) in PairPillPalette.defaultActions.indexed) ...[
                if (index > 0) const SizedBox(width: 6),
                Expanded(key: ValueKey(pill), child: PairCanvasAction(
                  icon: switch (pill) {
                    PairPill.voice => Icons.call_outlined,
                    PairPill.video => Icons.videocam_outlined,
                    _ => Icons.chat_bubble_outline_rounded,
                  },
                  label: pill.label,
                  unread: pill == PairPill.chat && widget.appState.unreadChat > 0,
                  onTap: switch (pill) {
                    PairPill.voice => () => widget.onStartCall('audio'),
                    PairPill.video => () => widget.onStartCall('video'),
                    _ => _openChat,
                  },
                )),
              ],
            ]),
            const SizedBox(height: 9),
            ],
            if (widget.ourWorldEnabled)
              Offstage(
                offstage: inHangout,
                child: _PairHomeFill(
                  key: ValueKey(('our-world', me.id, pair.id)),
                  available: available,
                  visible: worldHome,
                  children: (roomy) => [
                      Padding(
                        padding: EdgeInsets.only(bottom: 8 + 2 * roomy),
                        child: _OurWorldHero(
                          key: const ValueKey('home-hero-card'),
                          roomy: roomy,
                          daysTogether: daysTogether.toInt(),
                          myName: me.name,
                          partnerName: partner.name,
                          myPhoto: me.photos.firstOrNull?.thumb,
                          partnerPhoto: partner.photos.firstOrNull?.thumb,
                          online: partner.isOnline,
                          options: pairOptions(Colors.white),
                          notification: widget.showHomeNotifications
                              ? HomeNotificationButton(appState: widget.appState, onArtwork: true)
                              : null,
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.only(bottom: 8 + 2 * roomy),
                        child: Row(key: const ValueKey('home-action-row'), children: [
                          for (final (index, pill) in PairPillPalette.defaultActions.indexed) ...[
                            if (index > 0) const SizedBox(width: 8),
                            Expanded(child: PairCanvasAction(
                              compact: true,
                              roomy: roomy,
                              icon: switch (pill) {
                                PairPill.voice => Icons.call_outlined,
                                PairPill.video => Icons.videocam_outlined,
                                _ => Icons.chat_bubble_outline_rounded,
                              },
                              label: pill.label,
                              unread: pill == PairPill.chat && widget.appState.unreadChat > 0,
                              onTap: switch (pill) {
                                PairPill.voice => () => widget.onStartCall('audio'),
                                PairPill.video => () => widget.onStartCall('video'),
                                _ => _openChat,
                              },
                            )),
                          ],
                        ]),
                      ),
                      Padding(
                        padding: EdgeInsets.only(bottom: 8 + 2 * roomy),
                        child: widget.yourTurnBuilder?.call(context, widget.appState) ??
                            YourTurnCard(appState: widget.appState),
                      ),
                      if (!widget.bottomNavigation) Padding(
                        padding: EdgeInsets.only(bottom: 8 + 3 * roomy),
                        child: IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: _WorldEntrance(
                                roomy: roomy,
                                title: 'Hangout',
                                subtitle: 'Games · Draw · Watch',
                                asset: 'assets/art/pair-cinematic-scene.webp',
                                onTap: () => _openActivity(0),
                              )),
                              const SizedBox(width: 10),
                              Expanded(child: VibeTogetherButton(
                                myMood: me.mood,
                                partnerMood: partner.mood,
                                onSelected: (activity) => unawaited(_openVibe(activity)),
                                entryBuilder: (onTap) => _WorldEntrance(
                                  roomy: roomy,
                                  title: 'Mood Picks',
                                  subtitle: 'Bored? Pick something.',
                                  asset: 'assets/art/mood-picks.webp',
                                  onTap: onTap,
                                ),
                              )),
                            ],
                          ),
                        ),
                      ),
                      // Keep the task mounted while Hangout is open, but
                      // dispose the spark bar on navigation so a hold stops.
                      if (!inHangout) socialFooter(roomy: roomy),
                  ],
                ),
              ),
            if (widget.ourWorldEnabled && inHangout) ...[
              SizedBox(key: _gamesAnchor),
              Row(
                children: [
                  if (!widget.bottomNavigation) IconButton(
                    onPressed: _returnToWorld,
                    tooltip: 'Back to Our World',
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text('Hangout',
                        style: Theme.of(context).textTheme.headlineLarge),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              if (widget.bottomNavigation) ...[
                VibeTogetherButton(
                  myMood: me.mood,
                  partnerMood: partner.mood,
                  onSelected: (activity) => unawaited(_openVibe(activity)),
                  entryBuilder: (onTap) => _WorldEntrance(
                    horizontal: true,
                    title: 'Bored? Pick a mood',
                    subtitle: 'Find something to do together.',
                    asset: 'assets/art/mood-picks.webp',
                    onTap: onTap,
                  ),
                ),
                const SizedBox(height: 10),
              ],
            ],
            if (inHangout) ...[
              if (!widget.ourWorldEnabled) SizedBox(key: _gamesAnchor),
            _CinematicPairArt(tab: tabIdx),
            const SizedBox(height: 9),
            PairActivityTabs(
              selected: tabIdx,
              onSelected: widget.appState.setPairSubTab,
              cinematic: true,
            ),
            const SizedBox(height: 9),
            ResumeChessCard(
              key: ValueKey((me.id, pair.id, partner.id)),
              appState: widget.appState,
              pairId: pair.id,
              playerId: me.id,
              partnerId: partner.id,
              onResume: _resumeChess,
            ),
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
            ],
            if (!widget.ourWorldEnabled) ...[
              const SizedBox(height: 14),
              socialFooter(),
            ],
            if (!widget.ourWorldEnabled || (inHangout && tabIdx == 0)) ...[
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
          ],
          );
        }),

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
                child: Opacity(opacity: (1 - v).clamp(0.0, 1.0), child: Text(b.emoji, style: pairzeeEmojiStyle.copyWith(fontSize: 34))),
              ),
            ),
          ),
        ),

      ],
      ),
    );
  }
}

/// A single visual indicator, announced without relying on its color.
class _CinematicAvatar extends StatelessWidget {
  const _CinematicAvatar({required this.name, this.photo});

  final String name;
  final String? photo;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: c.isDark ? const Color(0xffe1d7ee) : Colors.white, width: 2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: AvatarBadge(name: name, photoUrl: photo, size: 65),
      ),
    );
  }
}

/// A shared home, not a reward ledger: the only progress shown is the
/// Fill the actual body, rather than assuming a particular phone height.
/// The scroll child can always exceed the viewport to fit a drawing or large
/// text. Measure the natural section heights (excluding distributed gaps),
/// then allocate genuine spare space to the artwork and controls. The
/// remaining space is shared across the section gaps, not below the sparks.
class _PairHomeFill extends StatefulWidget {
  const _PairHomeFill({
    super.key,
    required this.available,
    required this.visible,
    required this.children,
  });

  final double available;
  final bool visible;
  final List<Widget> Function(double roomy) children;

  @override
  State<_PairHomeFill> createState() => _PairHomeFillState();
}

class _PairHomeFillState extends State<_PairHomeFill> {
  final _measure = GlobalKey();
  double _roomy = 0;
  bool _measureScheduled = false;
  bool _fillSmallRemainder = false;

  void _scheduleMeasure() {
    if (_measureScheduled || !widget.visible || widget.available <= 0) return;
    _measureScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureScheduled = false;
      if (!mounted || !widget.visible) return;
      final flex = _measure.currentContext?.findRenderObject();
      if (flex is! RenderFlex || !flex.hasSize) return;
      // Section children are intrinsically sized, even when Column's
      // minimum height is the complete usable viewport.
      var natural = 0.0;
      RenderBox? child = flex.firstChild;
      while (child != null) {
        if (!child.hasSize) return;
        natural += child.size.height;
        child = flex.childAfter(child);
      }
      // One unit grows the hero, entrance art, controls and padding by
      // roughly 80dp. Damped adjustment leaves breathing room between
      // sections, and shrinks back to the base sizes if content needs it.
      final spare = widget.available - natural;
      // Grow the contents, not the empty space between them. This also
      // handles tall Android displays and recomputes when text/mood changes.
      final maxRoomy = (widget.available / 150).clamp(1.0, 4.25).toDouble();
      final next = (_roomy + (spare - 5) / 105)
          .clamp(0.0, maxRoomy).toDouble();
      final fillSmallRemainder = spare >= 0 && spare <= 12;
      if ((next - _roomy).abs() > .015 || fillSmallRemainder != _fillSmallRemainder) {
        setState(() {
          _roomy = next;
          _fillSmallRemainder = fillSmallRemainder;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    _scheduleMeasure();
    return NotificationListener<SizeChangedLayoutNotification>(
      onNotification: (_) {
        // Today’s Task and the optional mood/growth card can grow after an
        // asynchronous read. Re-measure after their layout, not during it.
        _scheduleMeasure();
        return false;
      },
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: widget.visible ? widget.available : 0),
        child: Column(
          key: _measure,
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: _fillSmallRemainder ? MainAxisAlignment.spaceBetween : MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final child in widget.children(_roomy))
              SizeChangedLayoutNotifier(child: child),
          ],
        ),
      ),
    );
  }
}

class _OurWorldHero extends StatelessWidget {
  const _OurWorldHero({
    super.key,
    required this.daysTogether, required this.myName, required this.partnerName,
    required this.online, required this.options, this.notification, this.myPhoto, this.partnerPhoto,
    this.roomy = 0,
  });
  final int daysTogether;
  final double roomy;
  final String myName, partnerName;
  final String? myPhoto, partnerPhoto;
  final bool online;
  final Widget options;
  final Widget? notification;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: Stack(
        children: [
          Positioned.fill(child: PairzeeNeutralArt(child: Image.asset(
            'assets/art/our-world-home.webp',
            fit: BoxFit.cover,
            alignment: Alignment.centerRight,
            excludeFromSemantics: true,
            errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xff28282b)),
          ))),
          const Positioned.fill(child: DecoratedBox(
            decoration: BoxDecoration(gradient: LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter,
              colors: [Color(0x99101010), Color(0x18101010), Color(0xe8101010)],
              stops: [0, .30, 1],
            )),
          )),
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 5, 7, 15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(child: Text('Our World',
                    style: text.labelLarge?.copyWith(color: Colors.white,
                      letterSpacing: 2, fontWeight: FontWeight.w700))),
                  options,
                  if (notification != null) ...[
                    const SizedBox(width: 4),
                    notification!,
                  ],
                ]),
                SizedBox(height: 36 + 54 * roomy),
                Row(
                  children: [
                    SizedBox(width: 66, height: 38, child: Stack(
                      children: [
                        PositionedDirectional(start: 28, child: AvatarBadge(
                          key: const ValueKey('world-partner-avatar'),
                          name: partnerName, photoUrl: partnerPhoto, size: 38,
                          isOnline: online, showPresence: online)),
                        PositionedDirectional(start: 0, child: AvatarBadge(
                          name: myName, photoUrl: myPhoto, size: 38)),
                      ],
                    )),
                    const SizedBox(width: 8),
                    Expanded(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${myName.split(' ').first} & ${partnerName.split(' ').first}',
                          key: const ValueKey('pair-cinematic-title'),
                          maxLines: 2, overflow: TextOverflow.ellipsis,
                          style: text.headlineSmall?.copyWith(color: Colors.white,
                            fontWeight: FontWeight.w800, height: 1.08)),
                        const SizedBox(height: 3),
                        Text('${online ? 'Online now' : 'Offline'} · Day $daysTogether together',
                          style: text.bodySmall?.copyWith(color: const Color(0xffeeeeee), height: 1.25)),
                      ],
                    )),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared visual treatment for the two distinct entrances.
class _WorldEntrance extends StatelessWidget {
  const _WorldEntrance({
    required this.title, required this.subtitle, required this.asset, required this.onTap,
    this.roomy = 0,
    this.horizontal = false,
  });
  final bool horizontal;
  final String title, subtitle, asset;
  final double roomy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final text = Theme.of(context).textTheme;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(21),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(gradient: c.frostedSurfaceGrad),
        child: InkWell(
        onTap: onTap,
        child: horizontal
            ? Row(
                children: [
                  SizedBox(width: 112, height: 94,
                    child: PairzeeNeutralArt(child: Image.asset(asset, fit: BoxFit.cover,
                      excludeFromSemantics: true))),
                  const SizedBox(width: 12),
                  Expanded(child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: text.titleMedium?.copyWith(
                          color: c.ink, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        Text(subtitle, style: text.bodySmall?.copyWith(color: c.ink2)),
                      ],
                    ),
                  )),
                  Icon(Icons.chevron_right_rounded, color: c.ink2),
                  const SizedBox(width: 8),
                ],
              )
            : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: (1.9 - .35 * roomy).clamp(1.15, 1.9).toDouble(),
              child: PairzeeNeutralArt(child: Image.asset(asset, fit: BoxFit.cover,
                excludeFromSemantics: true,
                errorBuilder: (_, __, ___) => DecoratedBox(
                  decoration: BoxDecoration(gradient: c.brandGrad)))),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: text.titleMedium?.copyWith(
                    color: c.ink, fontWeight: FontWeight.w800, height: 1.1)),
                  const SizedBox(height: 4),
                  Text(subtitle, style: text.bodySmall?.copyWith(color: c.ink2, height: 1.2)),
                ],
              ),
            ),
          ],
        ),
      )),
    );
  }
}

class _CinematicPairArt extends StatelessWidget {
  const _CinematicPairArt({required this.tab});

  final int tab;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final art = switch (tab) {
      2 => 'assets/art/pair-cinematic-draw.webp',
      3 => 'assets/art/pair-cinematic-watch.webp',
      _ => 'assets/art/pair-cinematic-scene.webp',
    };
    return ExcludeSemantics(
      child: AspectRatio(
        key: const ValueKey('pair-cinematic-art'),
        // Keep the gallery frame fixed while the three illustrations crossfade.
        aspectRatio: 2.10,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(25),
          child: Stack(fit: StackFit.expand, children: [
            AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 230),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              layoutBuilder: (current, previous) => Stack(
                fit: StackFit.expand,
                children: [...previous, if (current != null) current],
              ),
              child: PairzeeNeutralArt(
                key: ValueKey(('neutral-art', art)), child: Image.asset(
                art,
                key: ValueKey(art),
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => DecoratedBox(
                  decoration: BoxDecoration(gradient: c.brandGrad),
                  child: Center(child: Image.asset(
                    'assets/art/pair-two-links.png',
                    fit: BoxFit.contain,
                  )),
                ),
              )),
            ),
          ]),
        ),
      ),
    );
  }
}

class PairCanvasAction extends StatelessWidget {
  const PairCanvasAction({
    super.key,
    required this.icon, required this.label, required this.onTap,
    this.primary = false, this.unread = false, this.compact = false,
    this.tint = const PairPillTint(), this.roomy = 0,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary, unread, compact;
  final double roomy;
  final PairPillTint tint;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final edited = tint.background != null || tint.label != null;
    final fill = tint.background ?? (primary ? c.brandGrad.colors.first : c.glass2)
        .withValues(alpha: 1);
    final glass = pairCinematicGlass(c);
    final defaultInk = c.ink;
    final color = edited ? tint.readableLabel(defaultInk, defaultBackground: fill)
        : defaultInk;
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(compact ? 16 : 22),
          color: edited ? fill : null,
          gradient: !edited ? glass.gradient : null,
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: compact ? 44 + 8 * roomy : 52),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 3, vertical: 7 + (compact ? 2 * roomy : 0)),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Icon(icon, size: compact ? 20 + 2 * roomy : 23, color: color),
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
