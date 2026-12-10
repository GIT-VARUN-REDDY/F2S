import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/growth.dart';
import '../../theme/pairzee_theme.dart';

class SameBrainCard extends StatefulWidget {
  const SameBrainCard({
    super.key,
    this.load = ApiClient.growthStatus,
    this.submit = ApiClient.submitGrowthAnswer,
  });

  final Future<GrowthStatus> Function() load;
  final Future<GrowthStatus> Function(String, int, int) submit;

  @override
  State<SameBrainCard> createState() => _SameBrainCardState();
}

class _SameBrainCardState extends State<SameBrainCard>
    with WidgetsBindingObserver {
  GrowthStatus? _status;
  Timer? _poll;
  bool _expanded = false;
  bool _loading = false;
  bool _saving = false;
  bool _foreground = true;
  int? _choice;
  int? _guess;
  String? _error;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    _foreground = binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed;
    unawaited(_refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      unawaited(_refresh());
    } else {
      _poll?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    super.dispose();
  }

  bool get _waiting {
    final today = _status?.today;
    return today?.mine != null && today?.reveal == null;
  }

  void _queuePoll() {
    _poll?.cancel();
    if (!_foreground || _status?.enabled != true) return;
    // Faster while waiting for the reveal, otherwise only pick up a new day.
    _poll = Timer(
      Duration(seconds: _waiting ? 25 : 120),
      () => unawaited(_refresh()),
    );
  }

  void _apply(GrowthStatus next) {
    if (_status?.today?.id != next.today?.id) {
      _choice = null;
      _guess = null;
    }
    _status = next;
    _error = null;
  }

  Future<void> _refresh({bool reportFailure = false}) async {
    if (_loading || _saving) return;
    setState(() => _loading = true);
    try {
      final status = await widget.load();
      if (mounted) setState(() => _apply(status));
    } catch (_) {
      if (mounted && reportFailure) {
        setState(() => _error = 'Couldn’t refresh. Check your connection.');
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        _queuePoll();
      }
    }
  }

  Future<void> _send(GrowthChallenge challenge) async {
    final choice = _choice;
    final guess = _guess;
    if (_loading || _saving || choice == null || guess == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    // Resume automatic refresh after the mutation finishes.
    _poll?.cancel();
    try {
      final result = await widget.submit(challenge.id, choice, guess);
      if (mounted) setState(() => _apply(result));
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is ApiError
              ? error.message
              : 'Couldn’t save your picks. Try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        _queuePoll();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = _status?.today;
    if (_status?.enabled != true || today == null) {
      return const SizedBox.shrink();
    }
    final color = PairzeeColors.of(context);
    final count = _status?.weekCount;
    final mine = today.mine;
    final reveal = today.reveal;
    final theme = Theme.of(context).textTheme;
    return LiquidGlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      strong: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  gradient: color.brandGrad,
                ),
                child: Icon(
                  Icons.psychology_alt_outlined,
                  size: 22,
                  color: color.onAccent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Same Brain?', style: theme.titleMedium),
                    Text(
                      count == null
                          ? 'Daily challenge for two'
                          : '$count ${count == 1 ? "challenge" : "challenges"} together this week',
                      style: theme.bodySmall?.copyWith(color: color.ink2),
                    ),
                  ],
                ),
              ),
              if (mine != null || _expanded)
                IconButton(
                  tooltip: 'Refresh challenge',
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: _loading || _saving
                      ? null
                      : () => _refresh(reportFailure: true),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (mine == null && !_expanded) ...[
            Text(
              'Pick yours. Guess theirs. See how well you know each other.',
              style: theme.bodyMedium,
            ),
            const SizedBox(height: 10),
            PairzeeGradientButton(
              label: 'Play today',
              icon: Icons.bolt_rounded,
              onPressed: () => setState(() => _expanded = true),
            ),
          ] else ...[
            LiquidGlassCard(
              padding: const EdgeInsets.all(12),
              radius: 18,
              child: Text(today.prompt, style: theme.titleLarge),
            ),
            const SizedBox(height: 10),
            if (mine == null) ...[
              _choiceRow(
                'Your pick',
                today.choices,
                _choice,
                (value) => setState(() => _choice = value),
              ),
              const SizedBox(height: 8),
              _choiceRow(
                'Guess their pick',
                today.choices,
                _guess,
                (value) => setState(() => _guess = value),
              ),
              const SizedBox(height: 10),
              Text(
                'Your picks stay hidden until you both answer.',
                style: theme.bodySmall?.copyWith(color: color.ink2),
              ),
              const SizedBox(height: 10),
              PairzeeGradientButton(
                label: 'Lock in picks',
                loading: _saving,
                onPressed:
                    _choice != null && _guess != null && !_saving && !_loading
                        ? () => _send(today)
                        : null,
              ),
            ] else if (reveal != null) ...[
              Text('Your pick: ${today.choices[mine.choice]}'),
              Text('Their pick: ${today.choices[reveal.choice]}'),
              const SizedBox(height: 6),
              Text(
                'You guessed ${today.choices[mine.guess]}. '
                'They guessed ${today.choices[reveal.guess]}.',
                style: theme.bodySmall?.copyWith(color: color.ink2),
              ),
              const SizedBox(height: 6),
              Text(
                mine.guess == reveal.choice && reveal.guess == mine.choice
                    ? 'You both guessed right!'
                    : mine.guess == reveal.choice
                        ? 'You guessed their pick!'
                        : reveal.guess == mine.choice
                            ? 'They guessed your pick!'
                            : 'Two surprises today. Try again tomorrow.',
                style: theme.titleSmall,
              ),
            ] else
              Semantics(
                liveRegion: true,
                child: Text(
                  'Your picks are locked in. Both answers reveal when your pair finishes.',
                  style: theme.bodyMedium?.copyWith(color: color.ink2),
                ),
              ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: Text(_error!, style: TextStyle(color: color.danger)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _choiceRow(
    String label,
    List<String> choices,
    int? selected,
    ValueChanged<int> update,
  ) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            children: [
              for (var index = 0; index < choices.length; index++)
                ChoiceChip(
                  label: Text(choices[index]),
                  selected: selected == index,
                  onSelected: _saving ? null : (_) => update(index),
                ),
            ],
          ),
        ],
      );
}
