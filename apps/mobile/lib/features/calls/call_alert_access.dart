import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/native_call_bridge.dart';

/// A dismissible first-open guide and a persistent entry in Notifications.
/// Android owns the special access toggle; opening Pairzee never turns it on.
class CallAlertAccess extends StatefulWidget {
  const CallAlertAccess({
    super.key,
    this.settingsEntry = false,
    this.readAccess = NativeCallBridge.fullScreenAccess,
    this.openSettings = NativeCallBridge.openFullScreenSettings,
  });

  final bool settingsEntry;
  final Future<bool?> Function() readAccess;
  final Future<bool> Function() openSettings;

  @override
  State<CallAlertAccess> createState() => _CallAlertAccessState();
}

class _CallAlertAccessState extends State<CallAlertAccess> {
  static const _dismissKey = 'call_alert_access_guide_dismissed_v1';
  late final AppLifecycleListener _lifecycle;
  bool? _allowed;
  bool _dismissed = false;
  bool _opening = false;
  bool _cannotOpen = false;
  int _check = 0;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_refresh()));
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final check = ++_check;
    final allowed = await widget.readAccess();
    var dismissed = false;
    if (allowed == false && !widget.settingsEntry) {
      try {
        dismissed =
            (await SharedPreferences.getInstance()).getBool(_dismissKey) ??
                false;
      } catch (_) {
        // A temporary storage failure shouldn't prevent the user from setting up calls.
      }
    }
    if (!mounted || _check != check) return;
    setState(() {
      _allowed = allowed;
      _dismissed = _dismissed || dismissed;
      if (allowed == true) _cannotOpen = false;
    });
  }

  Future<void> _dismiss() async {
    setState(() => _dismissed = true);
    try {
      await (await SharedPreferences.getInstance()).setBool(_dismissKey, true);
    } catch (_) {}
  }

  Future<void> _open() async {
    if (_opening) return;
    setState(() {
      _opening = true;
      _cannotOpen = false;
    });
    final opened = await widget.openSettings();
    if (!mounted) return;
    setState(() {
      _opening = false;
      _cannotOpen = !opened;
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final allowed = _allowed;
    if (allowed == null || (!widget.settingsEntry && (allowed || _dismissed))) {
      return const SizedBox.shrink();
    }
    final fallback = _cannotOpen
        ? 'Open Android Settings and search for Full-screen notifications.'
        : null;
    if (widget.settingsEntry) {
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.phone_in_talk_outlined),
        title: const Text('Full-screen call alerts'),
        subtitle: Text(fallback ??
            (allowed
                ? 'Enabled on this device'
                : 'Off. Calls can still ring as notifications.')),
        trailing: const Icon(Icons.open_in_new_rounded),
        onTap: _opening ? null : _open,
      );
    }
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Show calls on the lock screen',
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 2),
            Text(fallback ??
                'Allow full-screen call alerts in Android settings.'),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Wrap(
                spacing: 4,
                children: [
                  TextButton(onPressed: _dismiss, child: const Text('Not now')),
                  TextButton(
                      onPressed: _opening ? null : _open,
                      child: const Text('Open settings')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
