import 'package:flutter/material.dart';
import '../../core/app_state.dart';
import '../../theme/pairzee_theme.dart';
import 'notifications_sheet.dart';

/// The only inbox entrance on Home; no persistent top toolbar.
class HomeNotificationButton extends StatelessWidget {
  const HomeNotificationButton({super.key, required this.appState, this.onArtwork = false});

  final AppState appState;
  final bool onArtwork;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: appState,
    builder: (context, _) {
      final c = PairzeeColors.of(context);
      final unread = appState.unreadNotifs;
      return Material(
        color: onArtwork ? const Color(0x554D436C) : c.glassSolid,
        shape: const CircleBorder(),
        child: IconButton(
          key: const ValueKey('home-floating-notifications'),
          tooltip: unread == 0 ? 'Notifications' : 'Notifications, $unread unread',
          onPressed: () => showNotificationsSheet(context, appState),
          icon: Badge(
            isLabelVisible: unread > 0,
            backgroundColor: c.ember,
            textColor: c.foregroundOn(c.ember),
            label: Text(unread > 99 ? '99+' : '$unread'),
            child: Icon(Icons.notifications_outlined,
              size: 25, color: onArtwork ? Colors.white : c.ink),
          ),
        ),
      );
    },
  );
}
