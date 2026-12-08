import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../theme/pairzee_theme.dart';

typedef LoadHangout = Future<Map<String, dynamic>?> Function(String pairId);
typedef SuggestHangout = Future<Map<String, dynamic>?> Function(
  String pairId, String activity, DateTime startsAt, String? expectedId,
);
typedef AcceptHangout = Future<Map<String, dynamic>?> Function(
  String pairId, String id,
);

const _activities = {'call': 'Call', 'watch': 'Watch', 'play': 'Play'};

class NextHangoutCard extends StatefulWidget {
  const NextHangoutCard({
    super.key,
    required this.appState,
    required this.pairId,
    required this.userId,
    this.load = ApiClient.getHangout,
    this.suggest = ApiClient.suggestHangout,
    this.accept = ApiClient.acceptHangout,
  });

  final AppState appState;
  final String pairId;
  final String userId;
  final LoadHangout load;
  final SuggestHangout suggest;
  final AcceptHangout accept;

  @override
  State<NextHangoutCard> createState() => _NextHangoutCardState();
}

class _Hangout {
  const _Hangout(this.id, this.activity, this.startsAt, this.proposedBy, this.accepted);
  final String id, activity, proposedBy;
  final DateTime startsAt;
  final bool accepted;

  static _Hangout? read(Map<String, dynamic>? json) {
    if (json == null) return null;
    if (json case {
      'id': final String id,
      'activity': final String activity,
      'startsAt': final String time,
      'proposedBy': final String author,
      'status': final String status,
    }) {
      final startsAt = DateTime.tryParse(time);
      if (id.isNotEmpty &&
          startsAt != null &&
          _activities.containsKey(activity) &&
          const {'pending', 'accepted'}.contains(status)) {
        return _Hangout(id, activity, startsAt, author, status == 'accepted');
      }
    }
    throw const FormatException('Unexpected hangout response');
  }
}

class _NextHangoutCardState extends State<NextHangoutCard>
    with WidgetsBindingObserver {
  _Hangout? _hangout;
  bool _loading = true;
  bool _working = false;
  bool _editing = false;
  bool _available = true;
  String? _error;
  String? _lastNotice;
  int _revision = 0;
  Timer? _expiry;

  bool get _current => mounted &&
      widget.appState.user?.id == widget.userId &&
      widget.appState.user?.pairId == widget.pairId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.appState.addListener(_checkInbox);
    _lastNotice = _latestNotice();
    unawaited(_load());
  }

  @override
  void dispose() {
    widget.appState.removeListener(_checkInbox);
    WidgetsBinding.instance.removeObserver(this);
    _expiry?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_current && state == AppLifecycleState.resumed && !_working) {
      unawaited(_load());
    }
  }

  String? _latestNotice() {
    for (final notice in widget.appState.notifications) {
      if (notice.type == 'system' &&
          notice.data['event'] == 'pair_hangout' &&
          notice.data['pairId'] == widget.pairId) {
        return notice.id;
      }
    }
    return null;
  }

  void _checkInbox() {
    final next = _latestNotice();
    if (!_current || next == null || next == _lastNotice || _working) return;
    _lastNotice = next;
    unawaited(_load());
  }

  void _show(_Hangout? value) {
    _expiry?.cancel();
    _hangout = value;
    if (value != null) {
      final duration = value.startsAt.difference(DateTime.now());
      _expiry = Timer(duration.isNegative ? Duration.zero : duration, () {
        if (!_current || !identical(_hangout, value)) return;
        setState(() => _hangout = null);
      });
    }
  }

  Future<void> _load({String? notice}) async {
    if (!_current || _working) return;
    final seq = ++_revision;
    setState(() => _loading = true);
    try {
      final value = _Hangout.read(await widget.load(widget.pairId));
      if (!_current || seq != _revision) return;
      setState(() {
        _available = true;
        _error = notice;
        _show(value);
      });
    } catch (error) {
      if (!_current || seq != _revision) return;
      setState(() {
        // An older server (or no longer active pair) has no Hangout endpoint.
        _available = !(error is ApiError && error.statusCode == 404);
        _error = 'Could not refresh your hangout. Try again.';
      });
    } finally {
      if (_current && seq == _revision) setState(() => _loading = false);
    }
  }

  Future<void> _write(Future<Map<String, dynamic>?> Function() mutate) async {
    if (!_current || _working || _loading) return;
    final seq = ++_revision;
    setState(() { _working = true; _error = null; });
    var conflict = false;
    try {
      final result = _Hangout.read(await mutate());
      if (!_current || seq != _revision) return;
      setState(() => _show(result));
    } catch (error) {
      if (!_current || seq != _revision) return;
      conflict = error is ApiError && error.code == 'HANGOUT_CHANGED';
      setState(() => _error = error is ApiError ? error.message : 'Could not save the hangout.');
    } finally {
      if (_current && seq == _revision) setState(() => _working = false);
    }
    if (!_current || seq != _revision) return;
    if (conflict) {
      await _load(notice: 'The plan changed. Review the latest time.');
    } else {
      _checkInbox();
    }
  }

  Future<void> _suggest() async {
    if (!_current || _editing || _loading || _working) return;
    _editing = true;
    final expectedId = _hangout?.id;
    try {
      final value = await showDialog<(String, DateTime)>(
        context: context,
        builder: (_) => _SuggestHangoutDialog(
          activity: _hangout?.activity ?? 'call',
        ),
      );
      if (!_current || value == null) return;
      final (activity, time) = value;
      if (_loading || _hangout?.id != expectedId) {
        await _load(notice: 'The plan changed. Review the latest time.');
        return;
      }
      await _write(() => widget.suggest(widget.pairId, activity, time, expectedId));
    } finally {
      _editing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_available || !_current || (_loading && _hangout == null && _error == null)) {
      return const SizedBox.shrink();
    }
    final value = _hangout;
    final colors = PairzeeColors.of(context);
    final strings = MaterialLocalizations.of(context);
    final local = value?.startsAt.toLocal();
    final when = local == null
        ? null
        : '${strings.formatMediumDate(local)} · ${strings.formatTimeOfDay(TimeOfDay.fromDateTime(local), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}';
    final mine = value?.proposedBy == widget.userId;
    final disabled = _working || _loading;
    return LiquidGlassCard(
      solid: true,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.event_available_outlined, color: colors.ink),
              const SizedBox(width: 8),
              Expanded(child: Text('Next Hangout', style: Theme.of(context).textTheme.titleMedium)),
              IconButton(
                tooltip: 'Refresh hangout',
                onPressed: disabled ? null : _load,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          if (!_loading && _error == null && value == null)
            const Text('Pick a time to call, watch, or play together.'),
          if (value != null) ...[
            Text('${_activities[value.activity]} · $when',
                style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(value.accepted ? 'Confirmed' : mine ? 'Waiting for your pair' : 'Your pair suggested this time'),
          ],
          if (_working || _loading) Text(_working ? 'Saving…' : 'Refreshing…'),
          if (_error != null)
            Semantics(liveRegion: true, child: Text(_error!, style: TextStyle(color: colors.danger))),
          if (value != null || _error == null)
            Wrap(
              spacing: 8,
              children: [
                if (value != null && !value.accepted && !mine)
                  FilledButton(
                    key: ValueKey(value.id),
                    onPressed: disabled ? null : () => _write(() => widget.accept(widget.pairId, value.id)),
                    child: const Text('Accept'),
                  ),
                OutlinedButton(
                  onPressed: disabled ? null : _suggest,
                  child: Text(value == null ? 'Suggest a time' : 'Suggest another time'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _SuggestHangoutDialog extends StatefulWidget {
  const _SuggestHangoutDialog({required this.activity});
  final String activity;

  @override
  State<_SuggestHangoutDialog> createState() => _SuggestHangoutDialogState();
}

class _SuggestHangoutDialogState extends State<_SuggestHangoutDialog> {
  late String _activity = widget.activity;
  late DateTime _date = DateTime.now().add(const Duration(hours: 1));
  late TimeOfDay _time = TimeOfDay.fromDateTime(_date);
  bool _invalid = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Suggest a hangout'),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final entry in _activities.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: _activity == entry.key,
                    onSelected: (_) => setState(() => _activity = entry.key),
                  ),
              ],
            ),
            TextButton.icon(
              icon: const Icon(Icons.calendar_today_outlined),
              onPressed: () async {
                final now = DateTime.now();
                final first = DateUtils.dateOnly(now);
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _date.isBefore(first) ? first : _date,
                  firstDate: first,
                  lastDate: DateTime(now.year, now.month, now.day + 30),
                );
                if (mounted && picked != null) setState(() { _date = picked; _invalid = false; });
              },
              label: Text(MaterialLocalizations.of(context).formatMediumDate(_date)),
            ),
            TextButton.icon(
              icon: const Icon(Icons.schedule),
              onPressed: () async {
                final picked = await showTimePicker(context: context, initialTime: _time);
                if (mounted && picked != null) setState(() { _time = picked; _invalid = false; });
              },
              label: Text(_time.format(context)),
            ),
            const Text('Time shown in your local time zone.'),
            if (_invalid) const Text('Choose a future time within 30 days.'),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final value = DateTime(_date.year, _date.month, _date.day, _time.hour, _time.minute);
            final now = DateTime.now();
            if (!value.isAfter(now) || value.difference(now) > const Duration(days: 30)) {
              setState(() => _invalid = true);
              return;
            }
            Navigator.pop(context, (_activity, value));
          },
          child: const Text('Send suggestion'),
        ),
      ],
    );
  }
}
