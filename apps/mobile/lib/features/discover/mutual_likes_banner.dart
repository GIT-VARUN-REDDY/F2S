import 'dart:async';

import 'package:flutter/material.dart';

import '../../theme/pairzee_theme.dart';

typedef MutualLikeSuggestion = ({String id, String name});

/// The server only sends confirmed, currently eligible reciprocal likes.
class MutualLikesBanner extends StatefulWidget {
  const MutualLikesBanner({
    super.key,
    required this.load,
    required this.requestPair,
    this.refreshHints,
    this.refreshPeriod = const Duration(seconds: 60),
  });

  final Future<List<MutualLikeSuggestion>> Function() load;
  final Future<bool> Function(String id) requestPair;
  final Stream<void>? refreshHints;
  final Duration refreshPeriod;

  @override
  State<MutualLikesBanner> createState() => _MutualLikesBannerState();
}

class _MutualLikesBannerState extends State<MutualLikesBanner> {
  MutualLikeSuggestion? _suggestion;
  final _sent = <String>{};
  Timer? _timer, _hintDelay;
  StreamSubscription<void>? _hints;
  late final AppLifecycleListener _lifecycle;
  bool _loading = false;
  bool _sending = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(_refresh()),
      onHide: _hide,
    );
    _timer = Timer.periodic(widget.refreshPeriod, (_) => unawaited(_refresh()));
    _hints = widget.refreshHints?.listen((_) {
      if (_hintDelay?.isActive == true) return;
      _hintDelay =
          Timer(const Duration(milliseconds: 320), () => unawaited(_refresh()));
    });
    unawaited(_refresh());
  }

  void _hide() {
    _generation++;
    if (_suggestion != null) setState(() => _suggestion = null);
  }

  Future<void> _refresh() async {
    if (!mounted || _loading || _sending) return;
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    _loading = true;
    final generation = _generation;
    try {
      final rows = await widget.load();
      if (!mounted || generation != _generation) return;
      final next = rows.where((row) => !_sent.contains(row.id)).firstOrNull;
      if (next != _suggestion) setState(() => _suggestion = next);
    } catch (_) {
      if (mounted && generation == _generation && _suggestion != null) {
        setState(() => _suggestion = null);
      }
    } finally {
      _loading = false;
    }
  }

  Future<void> _request(MutualLikeSuggestion suggestion) async {
    if (_sending || _suggestion != suggestion) return;
    _generation++;
    setState(() => _sending = true);
    try {
      final paired = await widget.requestPair(suggestion.id);
      if (!mounted) return;
      if (_sent.length >= 32) _sent.remove(_sent.first);
      _sent.add(suggestion.id);
      setState(() => _suggestion = null);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(paired
            ? 'You’re now paired with ${suggestion.name}.'
            : 'Pair request sent to ${suggestion.name}.'),
      ));
    } catch (_) {
      if (!mounted) return;
      setState(() => _suggestion = null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('This pair suggestion is no longer available.')),
      );
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        unawaited(_refresh());
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _hintDelay?.cancel();
    unawaited(_hints?.cancel());
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final suggestion = _suggestion;
    if (suggestion == null) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    return LiquidGlassCard(
      strong: true,
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      radius: 20,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final info = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('You both liked each other', style: text.titleSmall),
              Text(suggestion.name,
                  style: text.bodySmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
            ],
          );
          final action = FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            onPressed: _sending ? null : () => unawaited(_request(suggestion)),
            child: const Text('Pair now', textAlign: TextAlign.center),
          );
          if (constraints.maxWidth < 245 ||
              MediaQuery.textScalerOf(context).scale(12) > 18) {
            return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  info,
                  const SizedBox(height: 6),
                  action,
                ]);
          }
          return Row(children: [
            Expanded(child: info),
            const SizedBox(width: 10),
            action,
          ]);
        },
      ),
    );
  }
}
