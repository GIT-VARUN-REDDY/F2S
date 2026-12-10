import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/native_call_bridge.dart';
import '../../core/push_service.dart';
import '../../theme/pairzee_theme.dart';

/// First-open guidance lives in Pairzee. Android shows the regular notification
/// consent dialog here; only the optional full-screen special access uses Settings.
class CallAlertAccess extends StatefulWidget {
  const CallAlertAccess({
    super.key,
    this.settingsEntry = false,
    this.readNotifications = PushService.notificationsEnabled,
    this.requestNotifications = PushService.requestNotificationPermission,
    this.readAccess = NativeCallBridge.fullScreenAccess,
    this.openSettings = NativeCallBridge.openFullScreenSettings,
  });

  final bool settingsEntry;
  final Future<bool?> Function() readNotifications;
  final Future<bool?> Function() requestNotifications;
  final Future<bool?> Function() readAccess;
  final Future<bool> Function() openSettings;

  @override
  State<CallAlertAccess> createState() => _CallAlertAccessState();
}

class _CallAlertAccessState extends State<CallAlertAccess> {
  static const _dismissKey = 'call_alert_access_guide_dismissed_v2';
  late final AppLifecycleListener _lifecycle;
  bool? _notifications;
  bool? _fullScreen;
  bool _dismissed = false;
  bool _busy = false;
  bool _cannotOpen = false;
  bool _notificationRequestIncomplete = false;
  int _check = 0;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_refresh()));
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final check = ++_check;
    final statuses = await Future.wait([
      widget.readNotifications(),
      widget.readAccess(),
    ]);
    var dismissed = false;
    if (!widget.settingsEntry &&
        (statuses[0] == false || statuses[1] == false)) {
      try {
        dismissed =
            (await SharedPreferences.getInstance()).getBool(_dismissKey) ??
                false;
      } catch (_) {
        // Storage failure must not prevent calls or permission setup.
      }
    }
    if (!mounted || _check != check) return;
    setState(() {
      _notifications = statuses[0];
      _fullScreen = statuses[1];
      _dismissed = _dismissed || dismissed;
      if (_fullScreen == true) _cannotOpen = false;
      if (_notifications == true) _notificationRequestIncomplete = false;
    });
  }

  Future<void> _dismiss() async {
    setState(() => _dismissed = true);
    try {
      await (await SharedPreferences.getInstance()).setBool(_dismissKey, true);
    } catch (_) {}
  }

  Future<void> _requestNotifications() async {
    if (_busy) return;
    setState(() => _busy = true);
    final granted = await widget.requestNotifications();
    await _refresh();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _notificationRequestIncomplete =
          _notifications != true && granted != true;
    });
  }

  Future<void> _open() async {
    if (_busy || _fullScreen == null || _notifications == false) return;
    setState(() {
      _busy = true;
      _cannotOpen = false;
    });
    final opened = await widget.openSettings();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _cannotOpen = !opened && _fullScreen != true;
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final notifications = _notifications;
    final fullScreen = _fullScreen;
    final notificationsOff = notifications == false;
    final settingsFallback = _cannotOpen
        ? 'Open Android Settings and search for Full-screen notifications.'
        : null;
    final notificationHelp = _notificationRequestIncomplete
        ? 'Notifications are still off. If Android no longer asks, enable them in Settings → Apps → Pairzee → Notifications.'
        : 'Get chat, game invites, and calls when Pairzee is closed.';

    if (widget.settingsEntry) {
      if (notifications == null && fullScreen == null) {
        return const SizedBox.shrink();
      }
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (notifications != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                notificationsOff
                    ? Icons.notifications_outlined
                    : Icons.check_circle_outline_rounded,
              ),
              title: Text(
                notificationsOff
                    ? 'Allow notifications'
                    : 'Notifications enabled',
              ),
              subtitle: notificationsOff ? Text(notificationHelp) : null,
              onTap: notificationsOff && !_busy ? _requestNotifications : null,
            ),
          if (fullScreen != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.phone_in_talk_outlined),
              title: const Text('Full-screen call alerts'),
              subtitle: Text(
                notificationsOff
                    ? 'Allow notifications first.'
                    : settingsFallback ??
                        (fullScreen
                            ? 'Enabled on this device'
                            : 'Optional in Android settings. Calls can still ring as notifications.'),
              ),
              trailing: const Icon(Icons.open_in_new_rounded),
              onTap: _busy || notificationsOff ? null : _open,
            ),
        ],
      );
    }
    if (_dismissed || (!notificationsOff && fullScreen != false)) {
      return const SizedBox.shrink();
    }
    if (!notificationsOff) {
      return LiquidGlassCard(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        radius: 24,
        strong: true,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
        child: Column(
          children: [
            Row(
              children: [
                const _PermissionBadge(icon: Icons.phone_in_talk_outlined),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Show calls on the lock screen',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                settingsFallback ??
                    'Allow Pairzee to show incoming calls in full screen. '
                        'You’ll confirm in Android Settings.',
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: _busy ? null : _dismiss,
                    child: const Text('Not now'),
                  ),
                  FilledButton.tonal(
                    onPressed: _busy ? null : _open,
                    child: const Text('Allow in Settings'),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return LiquidGlassCard(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      radius: 24,
      strong: true,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const _PermissionBadge(icon: Icons.notifications_outlined),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(
                'Turn on notifications',
                style: Theme.of(context).textTheme.titleSmall,
              )),
            ],
          ),
          const SizedBox(height: 2),
          Text(notificationHelp),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Wrap(
              spacing: 4,
              children: [
                TextButton(
                  onPressed: _busy ? null : _dismiss,
                  child: const Text('Not now'),
                ),
                FilledButton.tonal(
                  onPressed: _busy ? null : _requestNotifications,
                  child: const Text('Allow notifications'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PermissionBadge extends StatelessWidget {
  const _PermissionBadge({required this.icon});
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFE7F5), Color(0xFFD8C2FA)],
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xBFFFFFFF)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(7),
        child: Icon(icon, size: 19, color: const Color(0xFF492A56)),
      ),
    );
  }
}
