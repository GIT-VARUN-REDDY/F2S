import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../core/growth.dart';
import '../../core/models.dart';
import '../../core/media_decode.dart';
import '../../theme/pairzee_theme.dart';
import '../growth/private_invite.dart';

typedef DiscoverPageLoader
    = Future<({List<ProfileDto> items, String? nextCursor})> Function({
  int minAge,
  int maxAge,
  int? maxKm,
  bool verifiedOnly,
  bool onlineOnly,
  List<String> genders,
  List<String> interests,
  String? cursor,
});

class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({
    super.key,
    required this.appState,
    this.loadPage = ApiClient.discover,
    this.loadRequests = ApiClient.pairRequests,
    this.loadGrowth = ApiClient.growthStatus,
  });
  final AppState appState;
  final DiscoverPageLoader loadPage;
  final Future<List<Map<String, dynamic>>> Function() loadRequests;
  final Future<GrowthStatus> Function() loadGrowth;

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen>
    with SingleTickerProviderStateMixin {
  List<ProfileDto> _items = [];
  List<Map<String, dynamic>> _requests = [];
  final Set<String> _skippedIds = {};
  int _index = 0;
  int _photoIdx = 0;
  String? _cursor;
  bool _loading = true;
  bool _paging = false;
  int _deckGeneration = 0;
  int _requestGeneration = 0;
  String? _error;
  bool _busy = false;

  int _minAge = 18;
  int _maxAge = 80;
  int? _maxKm;
  bool _onlineOnly = false;
  bool _verifiedOnly = false;
  final Set<String> _filterGenders = {};
  final Set<String> _filterInterests = {};

  final _drag = ValueNotifier<double>(0);
  late final AnimationController _snapCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  Animation<double>? _snapAnim;
  int? _tutorialStep;

  int get _activeFilterCount =>
      (_filterGenders.isNotEmpty ? 1 : 0) +
      (_filterInterests.isNotEmpty ? 1 : 0) +
      (_minAge != 18 || _maxAge != 80 ? 1 : 0) +
      (_maxKm != null ? 1 : 0) +
      (_onlineOnly ? 1 : 0) +
      (_verifiedOnly ? 1 : 0);

  @override
  void initState() {
    super.initState();
    _snapCtrl.addListener(() {
      if (_snapAnim != null && mounted) {
        _drag.value = _snapAnim!.value;
      }
    });
    _load(reset: true);
    _checkTutorial();
  }

  @override
  void dispose() {
    _snapCtrl.dispose();
    _drag.dispose();
    super.dispose();
  }

  Future<void> _checkTutorial() async {
    final uid = widget.appState.user?.id;
    if (uid == null) return;
    if (widget.appState.needsDiscoverTutorial) {
      if (mounted) setState(() => _tutorialStep = 0);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getBool('pairzee.discover_tutorial.$uid') ?? false;
    if (!seen && mounted) {
      setState(() => _tutorialStep = 0);
    }
  }

  Future<void> _closeTutorial() async {
    final uid = widget.appState.user?.id;
    widget.appState.needsDiscoverTutorial = false;
    if (mounted) setState(() => _tutorialStep = null);
    if (uid != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('pairzee.discover_tutorial.$uid', true);
    }
  }

  Future<void> _load({bool reset = false}) async {
    if (!reset && (_paging || _loading || _cursor == null)) return;
    if (reset) {
      _deckGeneration++;
      _snapCtrl.stop();
      _drag.value = 0;
      setState(() {
        _paging = false;
        _loading = true;
        _error = null;
        _index = 0;
        _photoIdx = 0;
        _cursor = null;
        _skippedIds.clear();
      });
    } else {
      setState(() {
        _paging = true;
        _error = null;
      });
    }
    final generation = _deckGeneration;
    try {
      if (reset) unawaited(_refreshRequests());
      final res = await widget.loadPage(
        minAge: _minAge,
        maxAge: _maxAge,
        maxKm: _maxKm,
        onlineOnly: _onlineOnly,
        verifiedOnly: _verifiedOnly,
        genders: _filterGenders.toList(),
        interests: _filterInterests.toList(),
        cursor: reset ? null : _cursor,
      );
      if (!mounted || generation != _deckGeneration) return;
      setState(() {
        final ids = reset ? <String>{} : _items.map((item) => item.id).toSet();
        final fresh = res.items.where((item) => ids.add(item.id));
        _items = [if (!reset) ..._items, ...fresh];
        _cursor = res.nextCursor;
        _paging = false;
        _loading = false;
      });
      _precacheAhead();
    } catch (e) {
      if (!mounted || generation != _deckGeneration) return;
      setState(() {
        _error =
            e is ApiError ? e.message : 'Could not load profiles. Try again.';
        _loading = false;
        _paging = false;
      });
    }
  }

  Future<void> _refreshRequests() async {
    final revision = ++_requestGeneration;
    try {
      final requests = await widget.loadRequests();
      if (mounted && revision == _requestGeneration) {
        setState(() => _requests = requests);
      }
    } catch (_) {
      // The deck is independent; preserve the last successful request list.
    }
  }

  void _precacheAhead() {
    for (int i = _index + 1; i <= _index + 2 && i < _items.length; i++) {
      final photos = _items[i].photos;
      if (photos.isNotEmpty) {
        precacheImage(NetworkImage(photos.first.url), context);
      }
    }
  }

  ProfileDto? get _current =>
      (_index >= 0 && _index < _items.length) ? _items[_index] : null;

  void _animateDragTo(double target, {VoidCallback? onDone}) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _snapCtrl.stop();
      _drag.value = target;
      onDone?.call();
      return;
    }
    _snapAnim = Tween<double>(begin: _drag.value, end: target).animate(
      CurvedAnimation(parent: _snapCtrl, curve: Curves.easeOutCubic),
    );
    unawaited(_snapCtrl.forward(from: 0).orCancel.then<void>((_) {
      if (mounted) onDone?.call();
    }, onError: (Object error) {
      if (error is! TickerCanceled) throw error;
    }));
  }

  void _onSwipeLeft() {
    final p = _current;
    if (p == null) return;
    _animateDragTo(-420, onDone: () {
      if (!mounted) return;
      _skippedIds.add(p.id);
      _drag.value = 0;
      setState(() {
        _index++;
        _photoIdx = 0;
      });
      _precacheAhead();
      ApiClient.swipe(p.id, 'skip').catchError((_) {});
      if (_items.length - _index <= 3 && _cursor != null) {
        _load(reset: false);
      }
    });
  }

  void _onSwipeRightBack() {
    if (_index <= 0) {
      _animateDragTo(0);
      return;
    }
    final prev = _items[_index - 1];
    _animateDragTo(380, onDone: () {
      if (!mounted) return;
      _drag.value = 0;
      setState(() {
        _index--;
        _photoIdx = 0;
      });
      if (_skippedIds.remove(prev.id)) {
        ApiClient.undoSkip().catchError((_) => null);
      }
    });
  }

  Future<void> _toggleHeart() async {
    final p = _current;
    if (p == null || _busy) return;
    if (p.reaction == 'heart') return;
    final generation = _deckGeneration;
    setState(() => _items[_index] = p.copyWith(reaction: 'heart'));
    try {
      await ApiClient.swipe(p.id, 'heart');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('You sent ${p.name} a heart ❤️')));
      }
    } catch (e) {
      if (mounted) {
        final index = _items.indexWhere((item) => item.id == p.id);
        if (generation == _deckGeneration && index >= 0) {
          setState(() => _items[index] = p);
        }
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  String? _requestIdFor(ProfileDto p, String dir) {
    for (final r in _requests) {
      final userMap = r['user'] as Map<String, dynamic>?;
      if (userMap?['id'] == p.id && r['direction'] == dir) {
        return r['id'] as String?;
      }
    }
    return null;
  }

  Future<void> _handlePairButton(ProfileDto p) async {
    if (p.relation == 'received') {
      final reqId = _requestIdFor(p, 'incoming');
      if (reqId == null) return;
      setState(() => _busy = true);
      try {
        await ApiClient.acceptPairRequest(reqId, widget.appState.user!.id);
        await widget.appState.refreshSession();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('You and ${p.name} are paired!')));
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(e.toString())));
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    } else if (p.relation == 'sent') {
      final reqId = _requestIdFor(p, 'outgoing');
      if (reqId == null) return;
      setState(() => _busy = true);
      try {
        await ApiClient.cancelPairRequest(reqId);
        if (!mounted) return;
        setState(() {
          _requestGeneration++;
          _requests.removeWhere((r) => r['id'] == reqId);
          _items[_index] = p.copyWith(relation: 'none');
        });
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Request cancelled.')));
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(e.toString())));
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    } else {
      await _sendRequestDialog();
    }
  }

  Future<void> _sendRequestDialog() async {
    final p = _current;
    if (p == null) return;
    final ctrl = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: LiquidGlassCard(
          solid: true,
          radius: 28,
          margin: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Ask ${p.name} to pair',
                  style: Theme.of(ctx).textTheme.headlineMedium),
              const SizedBox(height: 6),
              Text(
                'Pairzee is one pair at a time. Add an optional note with your request.',
                style: TextStyle(color: PairzeeColors.of(ctx).ink2),
              ),
              const SizedBox(height: 12),
              TextField(
                  controller: ctrl,
                  maxLength: 140,
                  decoration: const InputDecoration(
                      hintText: 'Write a quick hello...')),
              const SizedBox(height: 10),
              PairzeeGradientButton(
                  label: 'Send pair request',
                  onPressed: () => Navigator.pop(ctx, true)),
            ],
          ),
        ),
      ),
    );
    if (ok != true) {
      ctrl.dispose();
      return;
    }
    setState(() => _busy = true);
    try {
      final res = await ApiClient.sendPairRequest(p.id, message: ctrl.text);
      if (!mounted) return;
      if (res['paired'] == true) {
        await widget.appState.refreshSession();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('You are now paired with ${p.name}!')));
      } else {
        final i = _items.indexWhere((item) => item.id == p.id);
        if (i >= 0) {
          setState(() => _items[i] = _items[i].copyWith(relation: 'sent'));
        }
        unawaited(_refreshRequests());
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Pair request sent to ${p.name}.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      ctrl.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openFilters() async {
    var ages = RangeValues(_minAge.toDouble(), _maxAge.toDouble());
    var km = _maxKm;
    var online = _onlineOnly;
    var ver = _verifiedOnly;
    final selGen = Set<String>.from(_filterGenders);
    final selInt = Set<String>.from(_filterInterests);

    final apply = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => LiquidGlassCard(
          solid: true,
          radius: 28,
          margin: const EdgeInsets.all(12),
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.78,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                          child: Text('Filters',
                              style: Theme.of(ctx).textTheme.headlineMedium)),
                      TextButton(
                        onPressed: () => setS(() {
                          ages = const RangeValues(18, 80);
                          km = null;
                          online = false;
                          ver = false;
                          selGen.clear();
                          selInt.clear();
                        }),
                        child: const Text('Reset filters'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text('Show me',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: kGenders
                        .map(
                          (g) => PairzeeChip(
                            label: g.$2,
                            selected: selGen.contains(g.$1),
                            onTap: () => setS(() => selGen.contains(g.$1)
                                ? selGen.remove(g.$1)
                                : selGen.add(g.$1)),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 12),
                  Text(
                      'Age: ${ages.start.round()} to ${ages.end.round() >= 80 ? '80+' : ages.end.round()}',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  RangeSlider(
                      min: 18,
                      max: 80,
                      values: ages,
                      onChanged: (v) => setS(() => ages = v)),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                          child: Text(
                              km == null
                                  ? 'Distance: any'
                                  : 'Distance: within $km km',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700))),
                      TextButton(
                          onPressed: () =>
                              setS(() => km = km == null ? 50 : null),
                          child: Text(km == null ? 'Limit km' : 'Anywhere')),
                    ],
                  ),
                  if (km != null)
                    Slider(
                        min: 5,
                        max: 205,
                        divisions: 40,
                        value: km!.toDouble(),
                        onChanged: (v) => setS(() => km = v.round())),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Online now'),
                    subtitle: const Text('Only people active right now.'),
                    value: online,
                    onChanged: (v) => setS(() => online = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Verified only'),
                    subtitle:
                        const Text('Profiles that passed a selfie check.'),
                    value: ver,
                    onChanged: (v) => setS(() => ver = v),
                  ),
                  const SizedBox(height: 6),
                  const Text('Interests',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: kInterests.map((i) {
                      final on = selInt.contains(i.id);
                      return PairzeeChip(
                        label: '${i.emoji} ${i.label}',
                        fontSize: 12,
                        selected: on,
                        onTap: () => setS(
                            () => on ? selInt.remove(i.id) : selInt.add(i.id)),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  PairzeeGradientButton(
                      label: 'Show people',
                      onPressed: () => Navigator.pop(ctx, true)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (apply == true) {
      setState(() {
        _minAge = ages.start.round();
        _maxAge = ages.end.round();
        _maxKm = km;
        _onlineOnly = online;
        _verifiedOnly = ver;
        _filterGenders
          ..clear()
          ..addAll(selGen);
        _filterInterests
          ..clear()
          ..addAll(selInt);
      });
      _load(reset: true);
    }
  }

  Future<void> _openReport() async {
    final p = _current;
    if (p == null) return;
    String reason = kReportReasons.first.$1;
    final details = TextEditingController();
    final action = await showModalBottomSheet<String>(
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
                Row(
                  children: [
                    Icon(Icons.flag_rounded,
                        color: PairzeeColors.of(ctx).danger),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text('Report or block ${p.name}',
                            style: Theme.of(ctx).textTheme.headlineMedium)),
                  ],
                ),
                const SizedBox(height: 8),
                RadioGroup<String>(
                  groupValue: reason,
                  onChanged: (v) {
                    if (v != null) setS(() => reason = v);
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: kReportReasons
                        .map((r) => RadioListTile<String>(
                            dense: true, value: r.$1, title: Text(r.$2)))
                        .toList(),
                  ),
                ),
                TextField(
                    controller: details,
                    decoration:
                        const InputDecoration(hintText: 'Optional details')),
                const SizedBox(height: 12),
                PairzeeGradientButton(
                    label: 'Submit report & block',
                    onPressed: () => Navigator.pop(ctx, 'report')),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'block'),
                  child: Text('Just block ${p.name}',
                      style: TextStyle(
                          color: PairzeeColors.of(ctx).danger,
                          fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (action == 'report') {
      await ApiClient.reportUser(p.id, reason, details: details.text);
      if (mounted) _onSwipeLeft();
    } else if (action == 'block') {
      await ApiClient.blockUser(p.id);
      if (mounted) _onSwipeLeft();
    }
    details.dispose();
  }

  Widget _buildCard(ProfileDto p, {required bool front}) {
    final c = PairzeeColors.of(context);
    final idx = p.photos.isEmpty
        ? 0
        : (front ? _photoIdx.clamp(0, p.photos.length - 1) : 0);
    final mood = moodForId(p.mood);
    final shared = p.sharedInterests.toSet();
    final orderedInterests = [
      ...p.interests.where(shared.contains),
      ...p.interests.where((i) => !shared.contains(i)),
    ].take(8);
    final genderLabel =
        kGenders.where((g) => g.$1 == p.gender).firstOrNull?.$2 ?? '';
    final metaParts = [
      if (genderLabel.isNotEmpty) genderLabel,
      if (p.city.isNotEmpty) p.city,
      if (p.distanceKm != null)
        '${p.distanceKm! < 1 ? 'under 1' : p.distanceKm!.round()} km away',
    ].join(' · ');

    return LayoutBuilder(
      builder: (context, constraints) => LiquidGlassCard(
        padding: EdgeInsets.zero,
        radius: 30,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(30),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (p.photos.isNotEmpty)
                Image.network(
                  front ? p.photos[idx].url : p.photos[idx].thumb,
                  fit: BoxFit.cover,
                  cacheWidth: mediaDecodeWidth(context, constraints.maxWidth),
                  excludeFromSemantics: true,
                  errorBuilder: (_, __, ___) => _portraitPlaceholder(p, c),
                  frameBuilder: (_, child, frame, wasSynchronouslyLoaded) =>
                      wasSynchronouslyLoaded || frame != null
                          ? child
                          : _portraitPlaceholder(p, c),
                )
              else
                _portraitPlaceholder(p, c),
              if (front && p.photos.length > 1) ...[
                Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: () => setState(() => _photoIdx =
                            (_photoIdx - 1 + p.photos.length) %
                                p.photos.length),
                      ),
                    ),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: () => setState(() =>
                            _photoIdx = (_photoIdx + 1) % p.photos.length),
                      ),
                    ),
                  ],
                ),
                Positioned(
                  top: 10,
                  left: 16,
                  right: 16,
                  child: Row(
                    children: List.generate(
                      p.photos.length,
                      (i) => Expanded(
                        child: Container(
                          height: 3,
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(99),
                            color: i == idx ? Colors.white : Colors.white38,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              Positioned(
                top: 20,
                left: 14,
                right: 14,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (p.isOnline)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 5),
                        decoration: BoxDecoration(
                            color: const Color(0x8C080618),
                            borderRadius: BorderRadius.circular(99)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                    shape: BoxShape.circle, color: c.ok)),
                            const SizedBox(width: 6),
                            const Text('Online',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700)),
                          ],
                        ),
                      )
                    else
                      const SizedBox.shrink(),
                    if (front)
                      IconButton.filled(
                        tooltip: 'Report or block',
                        onPressed: _openReport,
                        style: IconButton.styleFrom(
                          backgroundColor: const Color(0xE12B1727),
                          foregroundColor: const Color(0xFFFFB0BE),
                        ),
                        icon: const Icon(Icons.flag_outlined, size: 20),
                      ),
                  ],
                ),
              ),
              if (front)
                Positioned(
                  top: 72,
                  left: 18,
                  right: 18,
                  child: IgnorePointer(
                    child: ValueListenableBuilder<double>(
                      valueListenable: _drag,
                      builder: (_, drag, unused) {
                        if (drag.abs() <= 24) return const SizedBox.shrink();
                        return Align(
                          alignment: drag < 0
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Opacity(
                            opacity: (drag.abs() / 90).clamp(0.0, 1.0),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 6),
                              decoration: BoxDecoration(
                                color: c.isDark
                                    ? (drag < 0 ? Colors.black87 : c.ember)
                                    : null,
                                gradient: c.isDark ? null : c.brandGrad,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                drag < 0 ? 'NEXT →' : '← BACK',
                                style: TextStyle(
                                    color: c.isDark ? Colors.white : c.onAccent,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.8),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  constraints:
                      BoxConstraints(maxHeight: constraints.maxHeight * .74),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  decoration: BoxDecoration(
                    border: Border(
                        top: BorderSide(
                            color: Colors.white
                                .withValues(alpha: c.isDark ? .22 : .86))),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: c.isDark
                          ? const [Color(0xF02C2035), Color(0xFA130F20)]
                          : const [Color(0xFAFFFAFD), Color(0xF9F5E8F4)],
                    ),
                  ),
                  child: SingleChildScrollView(
                    physics:
                        front ? null : const NeverScrollableScrollPhysics(),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      '${p.name}${p.age != null ? ', ${p.age}' : ''}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .headlineMedium,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (p.verified) ...[
                                    const SizedBox(width: 6),
                                    Icon(Icons.verified_rounded,
                                        color: c.ember, size: 20),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            _MatchRing(value: p.compat),
                          ],
                        ),
                        if (metaParts.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(metaParts,
                                style: TextStyle(color: c.ink2, fontSize: 13)),
                          ),
                        if (mood != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                  color: c.isDark ? Colors.white12 : c.glass2,
                                  borderRadius: BorderRadius.circular(99)),
                              child: Text('${mood.emoji} ${mood.label}',
                                  style: TextStyle(
                                      color:
                                          c.isDark ? Colors.white : c.onAccent,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600)),
                            ),
                          ),
                        if (p.bio.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(p.bio,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: c.isDark ? Colors.white : c.onAccent,
                                  fontSize: 14)),
                        ],
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: orderedInterests.take(4).map((id) {
                            final meta =
                                kInterests.where((i) => i.id == id).firstOrNull;
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(99),
                                color: c.isDark
                                    ? Colors.white.withValues(alpha: 0.16)
                                    : c.glass2,
                                border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.28),
                                    width: 1.0),
                              ),
                              child: Text(
                                meta != null
                                    ? '${meta.emoji} ${meta.label}'
                                    : id,
                                style: TextStyle(
                                    color: c.isDark ? Colors.white : c.onAccent,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600),
                              ),
                            );
                          }).toList(),
                        ),
                        if (p.relation == 'received')
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                  color: c.isDark
                                      ? c.ember.withValues(alpha: 0.35)
                                      : c.glass2,
                                  borderRadius: BorderRadius.circular(99)),
                              child: Text('🔔 ${p.name} wants to pair with you',
                                  style: TextStyle(
                                      color:
                                          c.isDark ? Colors.white : c.onAccent,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700)),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _portraitPlaceholder(ProfileDto p, PairzeeColors c) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(.02, -.38),
            radius: .94,
            colors: [
              Color.alphaBlend(c.ember.withValues(alpha: .19), c.bg2),
              c.bg2
            ],
          ),
        ),
        child: Align(
          alignment: const Alignment(0, -.38),
          child: AvatarBadge(name: p.name, size: 82),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final me = widget.appState.user;
    final p = _current;

    if (me?.pairId != null) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: LiquidGlassCard(
            strong: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.favorite_rounded, size: 42, color: c.ember),
                const SizedBox(height: 12),
                Text('You already have a pair',
                    style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 8),
                Text(
                    'Head over to your Pair Space to chat, play games, or call.',
                    style: TextStyle(color: c.ink2),
                    textAlign: TextAlign.center),
                const SizedBox(height: 16),
                PairzeeGradientButton(
                    label: 'Open Pair Space',
                    onPressed: () => widget.appState.setTab(1)),
              ],
            ),
          ),
        ),
      );
    }

    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                      child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('DISCOVER',
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: c.ink2,
                                    letterSpacing: 1.4,
                                    fontWeight: FontWeight.w800,
                                  )),
                      const SizedBox(height: 3),
                      Text('Find your pair',
                          style: Theme.of(context).textTheme.headlineLarge),
                      if ((me?.city.isNotEmpty ?? false) || (me?.lat != null))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.location_on_rounded,
                                size: 13, color: c.ember),
                            const SizedBox(width: 3),
                            Flexible(
                                child: Text(
                              me!.city.isNotEmpty ? me.city : 'GPS active',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 12,
                                  color: c.ink3,
                                  fontWeight: FontWeight.w600),
                            )),
                          ],
                        ),
                    ],
                  )),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _openFilters,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      shape: const StadiumBorder(),
                      minimumSize: const Size(48, 48),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.tune_rounded, size: 18, color: c.ember),
                        const SizedBox(width: 6),
                        Text('Filters',
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: c.ink)),
                        if (_activeFilterCount > 0) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(
                                color: c.ember,
                                borderRadius: BorderRadius.circular(99)),
                            child: Text('$_activeFilterCount',
                                style: TextStyle(
                                    color: c.onAccent,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800)),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              if (me != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: PrivateInviteEntry(
                      key: ValueKey(me.id), load: widget.loadGrowth),
                ),
              const SizedBox(height: 10),
              Expanded(
                child: _loading || (_paging && p == null)
                    ? const Stack(
                        alignment: Alignment.center,
                        children: [
                          Column(
                            children: [
                              Expanded(child: ShimmerBox(radius: 32)),
                              SizedBox(height: 12),
                              ShimmerBox(height: 52, radius: 18),
                            ],
                          ),
                          PairzeeDotLoader(label: 'Finding people'),
                        ],
                      )
                    : _error != null && (p == null || _cursor == null)
                        ? Center(
                            child: LiquidGlassCard(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.cloud_off_rounded,
                                      size: 30, color: c.ink2),
                                  const SizedBox(height: 10),
                                  Text('Couldn’t load Discover',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleLarge,
                                      textAlign: TextAlign.center),
                                  const SizedBox(height: 6),
                                  Text(_error!, textAlign: TextAlign.center),
                                  const SizedBox(height: 12),
                                  PairzeeGradientButton(
                                      label: 'Try again',
                                      onPressed: () =>
                                          _load(reset: _cursor == null)),
                                ],
                              ),
                            ),
                          )
                        : p == null
                            ? Center(
                                child: LiquidGlassCard(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.explore_outlined,
                                          size: 34, color: c.ink2),
                                      const SizedBox(height: 12),
                                      Text("You've seen everyone for now.",
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleLarge,
                                          textAlign: TextAlign.center),
                                      const SizedBox(height: 6),
                                      Text(
                                          'Swipe right to go back, loosen your filters, or check again.',
                                          style: TextStyle(color: c.ink3),
                                          textAlign: TextAlign.center),
                                      const SizedBox(height: 14),
                                      PairzeeGradientButton(
                                        label: _cursor == null
                                            ? 'Check again'
                                            : 'Load more',
                                        onPressed: () =>
                                            _load(reset: _cursor == null),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : Column(
                                children: [
                                  Expanded(
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        for (int o = 2; o >= 1; o--)
                                          if (_index + o < _items.length)
                                            Positioned.fill(
                                              child: IgnorePointer(
                                                child: ValueListenableBuilder<
                                                    double>(
                                                  valueListenable: _drag,
                                                  child: RepaintBoundary(
                                                    child: _buildCard(
                                                        _items[_index + o],
                                                        front: false),
                                                  ),
                                                  builder: (_, drag, card) {
                                                    final progress =
                                                        (drag.abs() / 220)
                                                            .clamp(0.0, 1.0);
                                                    return Transform.translate(
                                                      offset: Offset(
                                                          (o - progress) * 12,
                                                          (o - progress) * 4),
                                                      child: Transform.scale(
                                                        scale: (1 -
                                                                (o - progress) *
                                                                    0.045)
                                                            .clamp(0.85, 1.0),
                                                        child: Opacity(
                                                          opacity: (1 -
                                                                  (o - progress) *
                                                                      0.24)
                                                              .clamp(0.0, 1.0),
                                                          child: card,
                                                        ),
                                                      ),
                                                    );
                                                  },
                                                ),
                                              ),
                                            ),
                                        Positioned.fill(
                                          child: GestureDetector(
                                            onHorizontalDragUpdate: (d) {
                                              if (_snapCtrl.isAnimating) {
                                                _snapCtrl.stop();
                                              }
                                              final offset =
                                                  _drag.value + d.delta.dx;
                                              _drag.value =
                                                  _index == 0 && offset > 0
                                                      ? offset * 0.35
                                                      : offset;
                                            },
                                            onHorizontalDragCancel: () =>
                                                _animateDragTo(0),
                                            onHorizontalDragEnd: (d) {
                                              final vx =
                                                  d.velocity.pixelsPerSecond.dx;
                                              final offset = _drag.value;
                                              if (offset < -70 || vx < -420) {
                                                _onSwipeLeft();
                                              } else if ((offset > 70 ||
                                                      vx > 420) &&
                                                  _index > 0) {
                                                _onSwipeRightBack();
                                              } else {
                                                _animateDragTo(0);
                                              }
                                            },
                                            child:
                                                ValueListenableBuilder<double>(
                                              valueListenable: _drag,
                                              child: RepaintBoundary(
                                                  child: _buildCard(p,
                                                      front: true)),
                                              builder: (_, drag, card) {
                                                final progress =
                                                    (drag.abs() / 220)
                                                        .clamp(0.0, 1.0);
                                                return Opacity(
                                                  opacity: (1 - progress * 0.88)
                                                      .clamp(0.12, 1.0),
                                                  child: Transform.translate(
                                                    offset: Offset(drag,
                                                        drag.abs() * 0.03),
                                                    child: Transform.rotate(
                                                        angle: drag * 0.0009,
                                                        child: card),
                                                  ),
                                                );
                                              },
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      _HeartAction(
                                          active: p.reaction == 'heart',
                                          onTap: _toggleHeart),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: PairzeeGradientButton(
                                          label: p.relation == 'received'
                                              ? 'Accept request'
                                              : p.relation == 'sent'
                                                  ? 'Cancel request'
                                                  : 'Request to pair',
                                          loading: _busy,
                                          icon: p.relation == 'sent'
                                              ? Icons.close_rounded
                                              : p.relation == 'received'
                                                  ? Icons.check_rounded
                                                  : Icons.link_rounded,
                                          onPressed: () => _handlePairButton(p),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
              ),
            ],
          ),
        ),
        if (_tutorialStep != null)
          Positioned.fill(
            child: Container(
              color: Colors.black54,
              padding: const EdgeInsets.all(24),
              child: Center(
                child: LiquidGlassCard(
                  solid: true,
                  radius: 28,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        [
                          'Welcome to Discover 👋',
                          'Swipe Left & Right',
                          'Tap Photos & Send a Heart',
                          'Request to Pair & Stay Safe',
                        ][_tutorialStep!],
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 6),
                      Text('Step ${_tutorialStep! + 1} of 4',
                          style: TextStyle(
                              color: c.ember,
                              fontWeight: FontWeight.w700,
                              fontSize: 12)),
                      const SizedBox(height: 12),
                      Text(
                        [
                          'Every profile here is complete. Tap Filters at the top right to filter by gender, age, distance, online status, verified badge, and shared interests.',
                          'Swipe left on any card to move to the next person, or swipe right anytime to go back to the previous person.',
                          'Tap the left or right edge of a photo to flip pictures. Tap the Heart button below to send a quick heart.',
                          'Tap Request to pair to invite someone into your private Pair Space. Need to report or block? Tap the red flag icon at the top right of any card.',
                        ][_tutorialStep!],
                        style: TextStyle(color: c.ink2, height: 1.5),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          TextButton(
                              onPressed: _closeTutorial,
                              child: const Text('Skip')),
                          const Spacer(),
                          SizedBox(
                            width: 150,
                            child: PairzeeGradientButton(
                              label: _tutorialStep! < 3 ? 'Next' : 'Got it!',
                              onPressed: () {
                                if (_tutorialStep! < 3) {
                                  setState(
                                      () => _tutorialStep = _tutorialStep! + 1);
                                } else {
                                  _closeTutorial();
                                }
                              },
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
      ],
    );
  }
}

class _MatchRing extends StatelessWidget {
  const _MatchRing({required this.value});
  final int value;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return SizedBox(
      width: 44,
      height: 44,
      child: CustomPaint(
        painter:
            _MatchRingPainter(value: value, color: c.ember, dark: c.isDark),
        child: Center(
          child: Text('$value',
              style: TextStyle(
                  color: c.isDark ? Colors.white : c.ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w800)),
        ),
      ),
    );
  }
}

class _MatchRingPainter extends CustomPainter {
  const _MatchRingPainter(
      {required this.value, required this.color, required this.dark});
  final int value;
  final Color color;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2 - 3;
    canvas.drawCircle(center, r,
        Paint()..color = dark ? const Color(0x88080618) : Colors.white);
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..color = dark ? Colors.white24 : const Color(0xFFDCCDDD),
    );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: r),
      -math.pi / 2,
      (value.clamp(0, 100) / 100.0) * math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_MatchRingPainter old) =>
      old.value != value || old.color != color || old.dark != dark;
}

class _HeartAction extends StatelessWidget {
  const _HeartAction({required this.active, required this.onTap});
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return IconButton.filledTonal(
      tooltip: active ? 'Remove heart' : 'Send a heart',
      isSelected: active,
      onPressed: onTap,
      style: IconButton.styleFrom(
        minimumSize: const Size(52, 52),
        backgroundColor: active ? c.ember.withValues(alpha: .18) : c.glass2,
        foregroundColor: active ? c.ember : c.ink2,
        side: BorderSide(color: active ? c.ember : c.edgeStrong),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      icon: const Icon(Icons.favorite_border_rounded, size: 22),
      selectedIcon: const Icon(Icons.favorite_rounded, size: 22),
    );
  }
}
