import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api_client.dart';
import '../../core/growth.dart';
import '../../theme/pairzee_theme.dart';

class PrivateInviteEntry extends StatefulWidget {
  const PrivateInviteEntry({super.key, this.load = ApiClient.growthStatus});

  final Future<GrowthStatus> Function() load;

  @override
  State<PrivateInviteEntry> createState() => _PrivateInviteEntryState();
}

class _PrivateInviteEntryState extends State<PrivateInviteEntry>
    with WidgetsBindingObserver {
  GrowthStatus? _status;
  bool _loading = false;
  Timer? _boundary;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _boundary?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  Future<void> _load() async {
    if (_loading) return;
    _loading = true;
    try {
      final next = await widget.load();
      if (mounted) {
        setState(() => _status = next);
        _scheduleBoundary();
      }
    } catch (_) {
      // The optional pilot must not block normal Discover.
    } finally {
      _loading = false;
    }
  }

  void _scheduleBoundary() {
    _boundary?.cancel();
    final now = DateTime.now();
    final start = _status?.matchingStartsAt;
    final end = _status?.matchingEndsAt;
    if (start == null || end == null || !now.isBefore(end)) return;
    final next = now.isBefore(start) ? start : end;
    _boundary = Timer(next.difference(now), () {
      if (!mounted) return;
      setState(() {});
      _scheduleBoundary();
    });
  }

  Future<void> _open() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const PrivateInviteSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_status?.enabled != true) return const SizedBox.shrink();
    final theme = Theme.of(context).textTheme;
    final color = PairzeeColors.of(context);
    final start = _status?.matchingStartsAt;
    final end = _status?.matchingEndsAt;
    final now = DateTime.now();
    final matching = start != null && end != null && now.isBefore(end);
    final live = matching && !now.isBefore(start);
    final l10n = MaterialLocalizations.of(context);
    final use24h = MediaQuery.alwaysUse24HourFormatOf(context);
    String clock(DateTime value) => l10n.formatTimeOfDay(
          TimeOfDay.fromDateTime(value),
          alwaysUse24HourFormat: use24h,
        );
    final window = matching
        ? live
            ? 'Matching now · ends ${l10n.formatShortDate(end)} at ${clock(end)}'
            : 'Next matching hour · ${l10n.formatShortDate(start)} at ${clock(start)}'
        : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton.icon(
          onPressed: _open,
          icon: Icon(Icons.link_rounded, color: color.ember),
          label: const Text('Private invite'),
        ),
        if (window != null)
          Padding(
            padding: const EdgeInsets.only(left: 12, bottom: 5, right: 8),
            child: Text(
              window,
              style: theme.bodySmall?.copyWith(color: color.ink2),
            ),
          ),
      ],
    );
  }
}

class PrivateInviteSheet extends StatefulWidget {
  const PrivateInviteSheet({
    super.key,
    this.create = ApiClient.createGrowthInvite,
    this.redeem = ApiClient.redeemGrowthInvite,
  });

  final Future<String> Function() create;
  final Future<void> Function(String) redeem;

  @override
  State<PrivateInviteSheet> createState() => _PrivateInviteSheetState();
}

class _PrivateInviteSheetState extends State<PrivateInviteSheet> {
  final TextEditingController _input = TextEditingController();
  String? _code;
  String? _error;
  bool _creating = false;
  bool _redeeming = false;
  bool _sent = false;

  bool get _busy => _creating || _redeeming;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_busy) return;
    setState(() {
      _creating = true;
      _error = null;
    });
    try {
      final code = await widget.create();
      if (mounted) setState(() => _code = code);
    } catch (error) {
      if (mounted) setState(() => _error = _friendlyError(error));
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _redeem() async {
    if (_busy) return;
    final code = parseGrowthInvite(_input.text);
    if (code == null) {
      setState(() => _error = 'Enter the 8-character invite code or link.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _redeeming = true;
      _error = null;
    });
    try {
      await widget.redeem(code);
      if (mounted) setState(() => _sent = true);
    } catch (error) {
      if (mounted) setState(() => _error = _friendlyError(error));
    } finally {
      if (mounted) setState(() => _redeeming = false);
    }
  }

  String _friendlyError(Object error) => error is ApiError
      ? error.message
      : 'Couldn’t complete that. Please try again.';

  Future<void> _share(String code, BuildContext originContext) async {
    final box = originContext.findRenderObject();
    final origin = box is RenderBox && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
    try {
      await Share.share(growthInviteText(code), sharePositionOrigin: origin);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Couldn’t open sharing. You can copy the code.',
        );
      }
    }
  }

  Future<void> _copy(String code) async {
    try {
      await Clipboard.setData(ClipboardData(text: code));
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Invite code copied')));
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Couldn’t copy the code.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = PairzeeColors.of(context);
    final theme = Theme.of(context).textTheme;
    final code = _code;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: color.activePillGrad,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Icon(Icons.link_rounded,
                        color: color.activePillInk, size: 21),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                    child: Text('Private invite', style: theme.headlineSmall)),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Invite someone you know to try Same Brain? together. '
              'A pair only starts after the invite creator accepts the request.',
              style: theme.bodyMedium?.copyWith(color: color.ink2),
            ),
            const SizedBox(height: 16),
            if (code == null)
              PairzeeGradientButton(
                label: 'Create my invite',
                icon: Icons.link_rounded,
                loading: _creating,
                onPressed: _busy || _sent ? null : _create,
              )
            else ...[
              LiquidGlassCard(
                strong: true,
                padding:
                    const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
                child: SelectableText(
                  code,
                  style: theme.titleLarge?.copyWith(
                      letterSpacing: 3,
                      fontFeatures: const [FontFeature.tabularFigures()]),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Single-use code, valid for up to 24 hours.',
                style: theme.bodySmall?.copyWith(color: color.ink2),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  Builder(
                    builder: (buttonContext) => FilledButton.icon(
                      onPressed: () => _share(code, buttonContext),
                      icon: const Icon(Icons.share_rounded),
                      label: const Text('Share invite'),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _copy(code),
                    icon: const Icon(Icons.copy_rounded),
                    label: const Text('Copy code'),
                  ),
                ],
              ),
            ],
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Divider(),
            ),
            if (_sent)
              Semantics(
                liveRegion: true,
                child: Text(
                  'Request sent. You’ll be paired after the other person accepts.',
                  style: theme.titleMedium,
                ),
              )
            else ...[
              TextField(
                controller: _input,
                enabled: !_busy,
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Enter invite code',
                  hintText: '8 characters or invite link',
                  prefixIcon: Icon(Icons.vpn_key_outlined),
                ),
                onSubmitted: (_) => _redeem(),
              ),
              const SizedBox(height: 10),
              PairzeeGradientButton(
                label: 'Send pair request',
                icon: Icons.send_rounded,
                loading: _redeeming,
                onPressed: _busy ? null : _redeem,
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
      ),
    );
  }
}
