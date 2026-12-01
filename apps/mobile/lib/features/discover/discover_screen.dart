import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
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

class _DiscoverScreenState extends State<DiscoverScreen> {
  final List<ProfileDto> _items = [];
  int _index = 0;
  int _photoIdx = 0;
  String? _cursor;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  int _minAge = 18;
  int _maxAge = 50;
  int? _maxKm;
  bool _verifiedOnly = false;
  final Set<String> _filterInterests = {};

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    setState(() {
      if (reset) _loading = true;
      _error = null;
    });
    try {
      final page = await ApiClient.discover(
        minAge: _minAge,
        maxAge: _maxAge,
        maxKm: _maxKm,
        verifiedOnly: _verifiedOnly,
        interests: _filterInterests.toList(),
        cursor: reset ? null : _cursor,
      );
      if (!mounted) return;
      setState(() {
        if (reset) {
          _items
            ..clear()
            ..addAll(page.items);
          _index = 0;
          _photoIdx = 0;
        } else {
          _items.addAll(page.items);
        }
        _cursor = page.nextCursor;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  ProfileDto? get _current => _index < _items.length ? _items[_index] : null;

  void _advance() {
    setState(() {
      _index += 1;
      _photoIdx = 0;
    });
    if (_cursor != null && _index >= _items.length - 3) {
      _load(reset: false);
    }
  }

  Future<void> _swipe(String action) async {
    final p = _current;
    if (p == null || _busy) return;
    setState(() => _busy = true);
    try {
      await ApiClient.swipe(p.id, action);
      if (!mounted) return;
      if (action == 'skip') {
        _advance();
      } else {
        setState(() => _items[_index] = p.copyWith(reaction: action));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(action == 'heart' ? 'Sent a heart to ${p.name}' : 'Waved at ${p.name}')),
        );
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _undo() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final restored = await ApiClient.undoSkip();
      if (!mounted) return;
      if (restored != null) {
        setState(() {
          _items.insert(_index, restored);
          _photoIdx = 0;
        });
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _dailyPick() async {
    setState(() => _busy = true);
    try {
      final p = await ApiClient.dailyPick();
      if (!mounted) return;
      if (p == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No daily pick available right now.')));
        return;
      }
      setState(() {
        _items.insert(_index, p);
        _photoIdx = 0;
      });
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _busy = false);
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
      builder: (ctx) {
        final c = PairzeeColors.of(ctx);
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: LiquidGlassCard(
            solid: true,
            radius: 28,
            margin: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Pair request to ${p.name}', style: Theme.of(ctx).textTheme.headlineMedium),
                const SizedBox(height: 6),
                Text('Include an optional icebreaker note.', style: TextStyle(color: c.ink3)),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: kIcebreakers
                      .take(5)
                      .map((ice) => ActionChip(label: Text(ice, style: const TextStyle(fontSize: 12)), onPressed: () => ctrl.text = ice))
                      .toList(),
                ),
                const SizedBox(height: 12),
                TextField(controller: ctrl, maxLength: 140, decoration: const InputDecoration(hintText: 'Write a quick hello...')),
                const SizedBox(height: 10),
                PairzeeGradientButton(label: 'Send pair request', onPressed: () => Navigator.pop(ctx, true)),
              ],
            ),
          ),
        );
      },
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
        setState(() => _items[_index] = p.copyWith(relation: 'sent'));
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Pair request sent to ${p.name}.')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      ctrl.dispose();
      if (mounted) setState(() => _busy = false);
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
          child: SizedBox(
            height: 440,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Filters', style: Theme.of(ctx).textTheme.headlineMedium),
                const SizedBox(height: 12),
                Text('Age ${ages.start.round()} – ${ages.end.round()}'),
                RangeSlider(
                  min: 18,
                  max: 80,
                  values: ages,
                  onChanged: (v) => setS(() => ages = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Verified profiles only'),
                  value: ver,
                  onChanged: (v) => setS(() => ver = v),
                ),
                Row(
                  children: [
                    const Text('Distance: '),
                    ChoiceChip(label: const Text('Any'), selected: km == null, onSelected: (_) => setS(() => km = null)),
                    const SizedBox(width: 6),
                    ChoiceChip(label: const Text('25 km'), selected: km == 25, onSelected: (_) => setS(() => km = 25)),
                    const SizedBox(width: 6),
                    ChoiceChip(label: const Text('100 km'), selected: km == 100, onSelected: (_) => setS(() => km = 100)),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: kInterests
                          .take(18)
                          .map((i) => FilterChip(
                                label: Text('${i.emoji} ${i.label}'),
                                selected: selInt.contains(i.id),
                                onSelected: (v) => setS(() => v ? selInt.add(i.id) : selInt.remove(i.id)),
                              ))
                          .toList(),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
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
    final submit = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => LiquidGlassCard(
          solid: true,
          radius: 28,
          margin: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Report ${p.name}', style: Theme.of(ctx).textTheme.headlineMedium),
              RadioGroup<String>(
                groupValue: reason,
                onChanged: (v) {
                  if (v != null) setS(() => reason = v);
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: kReportReasons
                      .map(
                        (r) => RadioListTile<String>(
                          dense: true,
                          value: r.$1,
                          title: Text(r.$2),
                        ),
                      )
                      .toList(),
                ),
              ),
              TextField(controller: details, decoration: const InputDecoration(hintText: 'Optional details')),
              const SizedBox(height: 12),
              PairzeeGradientButton(label: 'Submit report & block', onPressed: () => Navigator.pop(ctx, true)),
            ],
          ),
        ),
      ),
    );
    if (submit == true) {
      await ApiClient.reportUser(p.id, reason, details: details.text);
      if (mounted) _advance();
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
                const Icon(Icons.favorite_rounded, size: 42),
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

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Discover', style: GoogleFonts.bricolageGrotesque(fontSize: 26, fontWeight: FontWeight.w800, color: c.ink)),
              Row(
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.auto_awesome, size: 16),
                    label: const Text('Daily'),
                    onPressed: _busy ? null : _dailyPick,
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    onPressed: _openFilters,
                    icon: const Icon(Icons.tune_rounded),
                    tooltip: 'Filters',
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Text(_error!))
                    : p == null
                        ? Center(
                            child: LiquidGlassCard(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text("You've seen everyone nearby for now."),
                                  const SizedBox(height: 12),
                                  PairzeeGradientButton(label: 'Refresh deck', onPressed: () => _load(reset: true)),
                                ],
                              ),
                            ),
                          )
                        : Column(
                            children: [
                              Expanded(
                                child: GestureDetector(
                                  onHorizontalDragEnd: (d) {
                                    if ((d.primaryVelocity ?? 0) < -300) _swipe('skip');
                                  },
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
                                          if (p.photos.length > 1)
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
                                            top: 12,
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
                                                IconButton(
                                                  style: IconButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white),
                                                  icon: const Icon(Icons.more_horiz_rounded),
                                                  onPressed: _openReport,
                                                ),
                                              ],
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
                                                  colors: [Color(0xE6050412), Color(0x80050412), Colors.transparent],
                                                ),
                                              ),
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Text(
                                                        '${p.name}${p.age != null ? ', ${p.age}' : ''}',
                                                        style: GoogleFonts.bricolageGrotesque(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800),
                                                      ),
                                                      if (p.verified) ...[
                                                        const SizedBox(width: 6),
                                                        Icon(Icons.verified_rounded, color: c.tide, size: 20),
                                                      ],
                                                    ],
                                                  ),
                                                  if (p.city.isNotEmpty)
                                                    Text(p.city, style: const TextStyle(color: Colors.white70, fontSize: 13)),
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
                              const SizedBox(height: 12),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  _CircleAction(icon: Icons.undo_rounded, color: c.ink2, onTap: _undo),
                                  const SizedBox(width: 10),
                                  _CircleAction(icon: Icons.close_rounded, color: c.ink, onTap: () => _swipe('skip')),
                                  const SizedBox(width: 10),
                                  _CircleAction(
                                    icon: Icons.waving_hand_rounded,
                                    color: p.reaction == 'wave' ? c.tide : c.ink2,
                                    onTap: () => _swipe('wave'),
                                  ),
                                  const SizedBox(width: 10),
                                  _CircleAction(
                                    icon: Icons.favorite_rounded,
                                    color: p.reaction == 'heart' ? c.ember : c.ink2,
                                    onTap: () => _swipe('heart'),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: PairzeeGradientButton(
                                      label: p.relation == 'sent' ? 'Requested ✓' : 'Ask to pair',
                                      onPressed: p.relation == 'sent' ? null : _sendRequestDialog,
                                    ),
                                  ),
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

class _CircleAction extends StatelessWidget {
  const _CircleAction({required this.icon, required this.color, required this.onTap});
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 48,
        height: 48,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: c.glass2,
          border: Border.all(color: c.edge),
        ),
        child: Icon(icon, color: color, size: 22),
      ),
    );
  }
}

