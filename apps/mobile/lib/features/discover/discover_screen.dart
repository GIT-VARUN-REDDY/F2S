import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../theme/pairzee_theme.dart';

class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({super.key, required this.appState});
  final AppState appState;

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> with SingleTickerProviderStateMixin {
  List<ProfileDto> _items = [];
  List<Map<String, dynamic>> _requests = [];
  final Set<String> _skippedIds = {};
  int _index = 0;
  int _photoIdx = 0;
  String? _cursor;
  bool _loading = true;
  String? _error;
  bool _busy = false;

  int _minAge = 18;
  int _maxAge = 45;
  int? _maxKm;
  bool _verifiedOnly = false;
  final Set<String> _filterInterests = {};

  double _dragX = 0;
  late final AnimationController _snapCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  Animation<double>? _snapAnim;
  int? _tutorialStep;

  @override
  void initState() {
    super.initState();
    _snapCtrl.addListener(() {
      if (_snapAnim != null && mounted) {
        setState(() => _dragX = _snapAnim!.value);
      }
    });
    _load(reset: true);
    _checkTutorial();
  }

  @override
  void dispose() {
    _snapCtrl.dispose();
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
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _index = 0;
        _photoIdx = 0;
        _cursor = null;
        _skippedIds.clear();
      });
    }
    try {
      final results = await Future.wait([
        ApiClient.discover(
          minAge: _minAge,
          maxAge: _maxAge,
          maxKm: _maxKm,
          verifiedOnly: _verifiedOnly,
          interests: _filterInterests.toList(),
          cursor: reset ? null : _cursor,
        ),
        if (reset) ApiClient.pairRequests().catchError((_) => <Map<String, dynamic>>[]) else Future.value(_requests),
      ]);
      final res = results[0] as ({List<ProfileDto> items, String? nextCursor});
      final reqs = results[1] as List<Map<String, dynamic>>;
      if (!mounted) return;
      setState(() {
        _items = reset ? res.items : [..._items, ...res.items];
        _cursor = res.nextCursor;
        _requests = reqs;
        _loading = false;
      });
      _precacheAhead();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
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

  ProfileDto? get _current => (_index >= 0 && _index < _items.length) ? _items[_index] : null;

  void _animateDragTo(double target, {VoidCallback? onDone}) {
    _snapAnim = Tween<double>(begin: _dragX, end: target).animate(
      CurvedAnimation(parent: _snapCtrl, curve: Curves.easeOutCubic),
    );
    _snapCtrl.forward(from: 0).whenComplete(() {
      if (mounted) onDone?.call();
    });
  }

  void _onSwipeLeft() {
    final p = _current;
    if (p == null) return;
    _animateDragTo(-420, onDone: () {
      if (!mounted) return;
      _skippedIds.add(p.id);
      setState(() {
        _dragX = 0;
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
      setState(() {
        _dragX = 0;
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
    final idx = _index;
    setState(() {
      _items[idx] = p.copyWith(reaction: 'heart');
    });
    try {
      await ApiClient.swipe(p.id, 'heart');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Sent a heart to ${p.name} ❤️')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _items[idx] = p);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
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
              Text('Ask ${p.name} to pair', style: Theme.of(ctx).textTheme.headlineMedium),
              const SizedBox(height: 6),
              Text(
                'Pairzee is one pair at a time. Add an optional note with your request.',
                style: TextStyle(color: PairzeeColors.of(ctx).ink2),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                maxLength: 140,
                decoration: const InputDecoration(hintText: 'Write a quick hello...'),
              ),
              const SizedBox(height: 10),
              PairzeeGradientButton(
                label: 'Send pair request',
                onPressed: () => Navigator.pop(ctx, true),
              ),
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
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('You are now paired with ${p.name}!')));
      } else {
        final reqs = await ApiClient.pairRequests().catchError((_) => _requests);
        if (!mounted) return;
        setState(() {
          _requests = reqs;
          _items[_index] = p.copyWith(relation: 'sent');
        });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Pair request sent to ${p.name}.')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      ctrl.dispose();
      if (mounted) setState(() => _busy = false);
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
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('You and ${p.name} are paired!')));
        }
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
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
          _requests.removeWhere((r) => r['id'] == reqId);
          _items[_index] = p.copyWith(relation: 'none');
        });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Request cancelled.')));
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    } else {
      await _sendRequestDialog();
    }
  }

  Future<void> _openFilters() async {
    var ages = RangeValues(_minAge.toDouble(), _maxAge.toDouble());
    var km = _maxKm;
    var ver = _verifiedOnly;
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
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Discover filters', style: Theme.of(ctx).textTheme.headlineMedium),
                const SizedBox(height: 12),
                Text('Age: ${ages.start.round()} – ${ages.end.round()}', style: const TextStyle(fontWeight: FontWeight.w600)),
                RangeSlider(
                  min: 18,
                  max: 70,
                  values: ages,
                  onChanged: (v) => setS(() => ages = v),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(km == null ? 'Distance: Anywhere' : 'Within $km km', style: const TextStyle(fontWeight: FontWeight.w600)),
                    TextButton(
                      onPressed: () => setS(() => km = km == null ? 50 : null),
                      child: Text(km == null ? 'Limit km' : 'Anywhere'),
                    ),
                  ],
                ),
                if (km != null)
                  Slider(
                    min: 5,
                    max: 250,
                    value: km!.toDouble(),
                    onChanged: (v) => setS(() => km = v.round()),
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Verified profiles only'),
                  value: ver,
                  onChanged: (v) => setS(() => ver = v),
                ),
                const SizedBox(height: 6),
                const Text('Shared interests', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: kInterests.take(16).map((i) {
                    final on = selInt.contains(i.id);
                    return FilterChip(
                      label: Text('${i.emoji} ${i.label}', style: const TextStyle(fontSize: 12)),
                      selected: on,
                      onSelected: (v) => setS(() => v ? selInt.add(i.id) : selInt.remove(i.id)),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                PairzeeGradientButton(label: 'Apply filters', onPressed: () => Navigator.pop(ctx, true)),
              ],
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
        _verifiedOnly = ver;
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
                    Icon(Icons.flag_rounded, color: PairzeeColors.of(ctx).danger),
                    const SizedBox(width: 8),
                    Expanded(child: Text('Report or block ${p.name}', style: Theme.of(ctx).textTheme.headlineMedium)),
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
                        .map((r) => RadioListTile<String>(dense: true, value: r.$1, title: Text(r.$2)))
                        .toList(),
                  ),
                ),
                TextField(controller: details, decoration: const InputDecoration(hintText: 'Optional details')),
                const SizedBox(height: 12),
                PairzeeGradientButton(label: 'Submit report & block', onPressed: () => Navigator.pop(ctx, 'report')),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'block'),
                  child: Text('Just block ${p.name}', style: TextStyle(color: PairzeeColors.of(ctx).danger, fontWeight: FontWeight.w700)),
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
                Text('You already have a pair', style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 8),
                Text('Head over to your Pair Space to chat, play games, or call.', style: TextStyle(color: c.ink2), textAlign: TextAlign.center),
                const SizedBox(height: 16),
                PairzeeGradientButton(label: 'Open Pair Space', onPressed: () => widget.appState.setTab(1)),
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
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Discover', style: Theme.of(context).textTheme.headlineLarge),
                      if ((me?.city.isNotEmpty ?? false) || (me?.lat != null))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.location_on_rounded, size: 13, color: c.ember),
                            const SizedBox(width: 3),
                            Text(
                              me!.city.isNotEmpty ? me.city : 'GPS active',
                              style: TextStyle(fontSize: 12, color: c.ink3, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                    ],
                  ),
                  SpringTap(
                    onTap: _openFilters,
                    child: LiquidGlassCard(
                      radius: 99,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.tune_rounded, size: 18, color: c.ember),
                          const SizedBox(width: 6),
                          Text('Filters', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.ink)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: _loading
                    ? const Column(
                        children: [
                          Expanded(child: ShimmerBox(radius: 28)),
                          SizedBox(height: 12),
                          ShimmerBox(height: 52, radius: 18),
                        ],
                      )
                    : _error != null
                        ? Center(
                            child: LiquidGlassCard(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(_error!, textAlign: TextAlign.center),
                                  const SizedBox(height: 12),
                                  PairzeeGradientButton(label: 'Retry', onPressed: () => _load(reset: true)),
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
                                      Text("You've seen everyone nearby for now.", style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
                                      const SizedBox(height: 6),
                                      Text('Swipe right to go back, adjust filters, or refresh.', style: TextStyle(color: c.ink3), textAlign: TextAlign.center),
                                      const SizedBox(height: 14),
                                      PairzeeGradientButton(label: 'Refresh deck', onPressed: () => _load(reset: true)),
                                    ],
                                  ),
                                ),
                              )
                            : Column(
                                children: [
                                  Expanded(
                                    child: GestureDetector(
                                      onPanUpdate: (d) {
                                        if (_snapCtrl.isAnimating) _snapCtrl.stop();
                                        setState(() {
                                          _dragX += d.delta.dx;
                                          if (_index == 0 && _dragX > 0) _dragX *= 0.35;
                                        });
                                      },
                                      onPanEnd: (d) {
                                        final vx = d.velocity.pixelsPerSecond.dx;
                                        if (_dragX < -70 || vx < -420) {
                                          _onSwipeLeft();
                                        } else if ((_dragX > 70 || vx > 420) && _index > 0) {
                                          _onSwipeRightBack();
                                        } else {
                                          _animateDragTo(0);
                                        }
                                      },
                                      child: Transform.translate(
                                        offset: Offset(_dragX, _dragX.abs() * 0.04),
                                        child: Transform.rotate(
                                          angle: _dragX * 0.0011,
                                          child: LiquidGlassCard(
                                            padding: EdgeInsets.zero,
                                            radius: 28,
                                            child: ClipRRect(
                                              borderRadius: BorderRadius.circular(28),
                                              child: Stack(
                                                fit: StackFit.expand,
                                                children: [
                                                  if (p.photos.isNotEmpty)
                                                    Image.network(
                                                      p.photos[_photoIdx.clamp(0, p.photos.length - 1)].url,
                                                      fit: BoxFit.cover,
                                                    )
                                                  else
                                                    Container(color: c.bg2),
                                                  if (p.photos.length > 1) ...[
                                                    Row(
                                                      children: [
                                                        Expanded(
                                                          child: GestureDetector(
                                                            behavior: HitTestBehavior.translucent,
                                                            onTap: () => setState(() => _photoIdx = (_photoIdx - 1).clamp(0, p.photos.length - 1)),
                                                          ),
                                                        ),
                                                        Expanded(
                                                          child: GestureDetector(
                                                            behavior: HitTestBehavior.translucent,
                                                            onTap: () => setState(() => _photoIdx = (_photoIdx + 1).clamp(0, p.photos.length - 1)),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                    Positioned(
                                                      top: 8,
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
                                                                color: i == _photoIdx ? Colors.white : Colors.white38,
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                  Positioned(
                                                    top: 18,
                                                    left: 12,
                                                    right: 12,
                                                    child: Row(
                                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                      children: [
                                                        Container(
                                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                                          decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(99)),
                                                          child: Row(
                                                            mainAxisSize: MainAxisSize.min,
                                                            children: [
                                                              Container(
                                                                width: 7,
                                                                height: 7,
                                                                decoration: BoxDecoration(shape: BoxShape.circle, color: p.isOnline ? c.ok : Colors.white54),
                                                              ),
                                                              const SizedBox(width: 6),
                                                              Text('${p.compat}% match', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                                                            ],
                                                          ),
                                                        ),
                                                        SpringTap(
                                                          onTap: _openReport,
                                                          child: Container(
                                                            width: 38,
                                                            height: 38,
                                                            decoration: const BoxDecoration(
                                                              shape: BoxShape.circle,
                                                              color: Colors.black54,
                                                            ),
                                                            child: const Icon(Icons.flag_rounded, color: Color(0xFFFF4D6D), size: 20),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  if (_dragX.abs() > 24)
                                                    Positioned(
                                                      top: 72,
                                                      left: _dragX > 0 ? 18 : null,
                                                      right: _dragX < 0 ? 18 : null,
                                                      child: Opacity(
                                                        opacity: (_dragX.abs() / 90).clamp(0.0, 1.0),
                                                        child: Container(
                                                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                                          decoration: BoxDecoration(
                                                            color: _dragX < 0 ? Colors.black87 : c.ember,
                                                            borderRadius: BorderRadius.circular(99),
                                                          ),
                                                          child: Text(
                                                            _dragX < 0 ? 'NEXT →' : '← BACK',
                                                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, letterSpacing: 0.8),
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  Positioned(
                                                    left: 0,
                                                    right: 0,
                                                    bottom: 0,
                                                    child: Container(
                                                      padding: const EdgeInsets.all(18),
                                                      decoration: const BoxDecoration(
                                                        gradient: LinearGradient(
                                                          begin: Alignment.bottomCenter,
                                                          end: Alignment.topCenter,
                                                          colors: [Color(0xE8050412), Color(0x88050412), Colors.transparent],
                                                        ),
                                                      ),
                                                      child: Column(
                                                        crossAxisAlignment: CrossAxisAlignment.start,
                                                        children: [
                                                          Row(
                                                            children: [
                                                              Text(
                                                                '${p.name}${p.age != null ? ', ${p.age}' : ''}',
                                                                style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800),
                                                              ),
                                                              if (p.verified) ...[
                                                                const SizedBox(width: 6),
                                                                Icon(Icons.verified_rounded, color: c.ember, size: 20),
                                                              ],
                                                            ],
                                                          ),
                                                          if (p.city.isNotEmpty || p.distanceKm != null)
                                                            Text(
                                                              [
                                                                if (p.city.isNotEmpty) '📍 ${p.city}',
                                                                if (p.distanceKm != null) '${p.distanceKm! < 1 ? '<1' : p.distanceKm!.round()} km away',
                                                              ].join(' · '),
                                                              style: const TextStyle(color: Colors.white70, fontSize: 13),
                                                            ),
                                                          if (p.bio.isNotEmpty) ...[
                                                            const SizedBox(height: 6),
                                                            Text(p.bio, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 14)),
                                                          ],
                                                          const SizedBox(height: 8),
                                                          Wrap(
                                                            spacing: 6,
                                                            runSpacing: 4,
                                                            children: p.interests.take(5).map((id) {
                                                              final meta = kInterests.where((i) => i.id == id).firstOrNull;
                                                              return Container(
                                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                                decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99)),
                                                                child: Text(meta != null ? '${meta.emoji} ${meta.label}' : id, style: const TextStyle(color: Colors.white, fontSize: 11)),
                                                              );
                                                            }).toList(),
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
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      _HeartAction(
                                        active: p.reaction == 'heart',
                                        onTap: _toggleHeart,
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: PairzeeGradientButton(
                                          label: p.relation == 'received'
                                              ? 'Accept request'
                                              : p.relation == 'sent'
                                                  ? 'Cancel request'
                                                  : 'Ask to pair',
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
                          'Ask to Pair & Stay Safe',
                        ][_tutorialStep!],
                        style: Theme.of(context).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Step ${_tutorialStep! + 1} of 4',
                        style: TextStyle(color: c.ember, fontWeight: FontWeight.w700, fontSize: 12),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        [
                          'Every person here has a complete profile. Tap Filters at the top right to filter by age, distance, verified badge, and shared interests.',
                          'Swipe left on a card to move to the next person, or swipe right anytime to go back to the previous person.',
                          'Tap the left or right half of any photo to cycle pictures. Tap the Heart button below to send a quick heart.',
                          'Tap Ask to pair to invite someone into your private Pair Space. Need to report or block someone? Tap the red flag icon at the top right of their card.',
                        ][_tutorialStep!],
                        style: TextStyle(color: c.ink2, height: 1.5),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          TextButton(onPressed: _closeTutorial, child: const Text('Skip')),
                          const Spacer(),
                          SizedBox(
                            width: 150,
                            child: PairzeeGradientButton(
                              label: _tutorialStep! < 3 ? 'Next' : 'Got it!',
                              onPressed: () {
                                if (_tutorialStep! < 3) {
                                  setState(() => _tutorialStep = _tutorialStep! + 1);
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

class _HeartAction extends StatelessWidget {
  const _HeartAction({required this.active, required this.onTap});
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return SpringTap(
      onTap: onTap,
      child: Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: active ? c.ember.withValues(alpha: 0.18) : c.glass2,
          border: Border.all(color: active ? c.ember : c.edge),
        ),
        child: Icon(Icons.favorite_rounded, color: active ? c.ember : c.ink2, size: 24),
      ),
    );
  }
}
