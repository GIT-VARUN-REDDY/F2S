import 'package:flutter/material.dart';
import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../theme/pairzee_theme.dart';

Future<void> showNotificationsSheet(BuildContext context, AppState appState) async {
  await appState.loadNotifications();
  if (!context.mounted) return;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => AnimatedBuilder(
      animation: appState,
      builder: (ctx, _) {
        final c = PairzeeColors.of(ctx);
        return LiquidGlassCard(
          solid: true,
          radius: 28,
          margin: const EdgeInsets.all(10),
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.72,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Notifications', style: Theme.of(ctx).textTheme.headlineMedium),
                    TextButton(
                      onPressed: appState.markAllNotifsRead,
                      child: const Text('Mark all read'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: appState.notifications.isEmpty
                      ? Center(child: Text('You are all caught up.', style: TextStyle(color: c.ink3)))
                      : ListView.separated(
                          itemCount: appState.notifications.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final n = appState.notifications[i];
                            final actor = n.actor;
                            final actorName = (actor?['name'] as String?) ?? 'Someone';
                            final reqId = n.data['requestId'] as String?;

                            String title;
                            if (n.type == 'pair_request') {
                              title = '$actorName asked to pair with you';
                            } else if (n.type == 'pair_accepted') {
                              title = '$actorName accepted your pair request';
                            } else if (n.type == 'reaction') {
                              title = n.data['reaction'] == 'heart' ? '$actorName sent you a heart 💜' : '$actorName waved at you 👋';
                            } else if (n.type == 'invite_joined') {
                              title = '${n.data['inviteeName'] ?? actorName} joined using your invite';
                            } else if (n.type == 'unpaired') {
                              title = '$actorName ended the pair';
                            } else {
                              title = (n.data['message'] as String?) ?? 'Pairzee update';
                            }

                            return LiquidGlassCard(
                              padding: const EdgeInsets.all(12),
                              radius: 18,
                              strong: n.isUnread,
                              onTap: () {
                                Navigator.pop(ctx);
                                appState.handleNotificationRoute(n.type == 'pair_accepted' ? '/pair' : '/discover', n.data);
                              },
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      AvatarBadge(name: actorName, size: 38),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                                      ),
                                      if (n.isUnread)
                                        Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, gradient: c.brandGrad)),
                                    ],
                                  ),
                                  if (n.type == 'pair_request' && reqId != null && appState.user?.pairId == null) ...[
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: OutlinedButton(
                                            onPressed: () async {
                                              await ApiClient.declinePairRequest(reqId);
                                              await appState.loadNotifications();
                                            },
                                            child: const Text('Decline'),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: PairzeeGradientButton(
                                            height: 40,
                                            label: 'Accept',
                                            onPressed: () async {
                                              await ApiClient.acceptPairRequest(reqId, appState.user!.id);
                                              await appState.refreshSession();
                                              if (ctx.mounted) Navigator.pop(ctx);
                                            },
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

