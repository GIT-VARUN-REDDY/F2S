import 'dart:async';

import 'package:flutter/material.dart';
import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../theme/pairzee_theme.dart';
import '../calls/call_alert_access.dart';

String _timeAgo(String iso) {
  final dt = DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return '';
  final diff = DateTime.now().difference(dt);
  if (diff.inSeconds < 60) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return '${dt.day}/${dt.month}/${dt.year}';
}

Future<void> showNotificationsSheet(BuildContext context, AppState appState) async {
  // Open immediately and let the sheet render cached or loading content.
  unawaited(appState.loadNotifications());

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => AnimatedBuilder(
      animation: appState,
      builder: (ctx, _) {
        final c = PairzeeColors.of(ctx);
        final paired = appState.user?.pairId != null;
        return LiquidGlassCard(
          solid: true,
          radius: 28,
          margin: const EdgeInsets.all(10),
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.74,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Notifications', style: Theme.of(ctx).textTheme.headlineMedium)),
                    if (appState.notifications.isNotEmpty) ...[
                      TextButton(
                        onPressed: appState.markAllNotifsRead,
                        child: const Text('Mark read'),
                      ),
                      TextButton(
                        onPressed: () async {
                          await ApiClient.clearNotifications();
                          await appState.loadNotifications(force: true);
                        },
                        child: Text('Clear', style: TextStyle(color: c.danger)),
                      ),
                    ],
                  ],
                ),
                const CallAlertAccess(settingsEntry: true),
                const SizedBox(height: 8),
                Expanded(
                  child: appState.notifications.isEmpty
                      ? Center(
                          child: appState.notificationsLoading
                              ? const PairzeeDotLoader(label: 'Loading notifications')
                              : appState.notificationsLoadFailed
                                  ? Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Text('Could not load notifications.'),
                                        TextButton(
                                          onPressed: appState.loadNotifications,
                                          child: const Text('Try again'),
                                        ),
                                      ],
                                    )
                                  : Text('You are all caught up.', style: TextStyle(color: c.ink3)),
                        )
                      : ListView.separated(
                          itemCount: appState.notifications.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (_, i) {
                            final n = appState.notifications[i];
                            final actor = n.actor;
                            final actorName = (actor?['name'] as String?) ?? 'Someone';
                            final actorPhoto = actor?['photo'] as String?;
                            final reqId = n.data['requestId'] as String?;
                            final reqMsg = n.data['message'] as String?;

                            String title;
                            if (n.type == 'pair_request') {
                              title = '$actorName asked to pair with you';
                            } else if (n.type == 'pair_accepted') {
                              title = '$actorName accepted your pair request';
                            } else if (n.type == 'reaction') {
                              title = n.data['reaction'] == 'heart' ? '$actorName sent you a heart ❤️' : '$actorName waved at you 👋';
                            } else if (n.type == 'invite_joined') {
                              title = '${n.data['inviteeName'] ?? actorName} joined using your invite';
                            } else if (n.type == 'unpaired') {
                              title = '$actorName ended the pair';
                            } else {
                              title = (n.data['message'] as String?) ?? 'Pairzee update';
                            }

                            final ago = _timeAgo(n.createdAt);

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
                                      AvatarBadge(name: actorName, photoUrl: actorPhoto, size: 38),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
                                            if (ago.isNotEmpty)
                                              Text(ago, style: TextStyle(fontSize: 11, color: c.ink3)),
                                          ],
                                        ),
                                      ),
                                      if (n.isUnread)
                                        Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, gradient: c.brandGrad)),
                                    ],
                                  ),
                                  if (n.type == 'pair_request' && reqMsg != null && reqMsg.trim().isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: c.glass2,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text('“$reqMsg”', style: TextStyle(color: c.ink2, fontStyle: FontStyle.italic, fontSize: 13)),
                                    ),
                                  ],
                                  if (n.type == 'pair_request' && reqId != null) ...[
                                    const SizedBox(height: 10),
                                    if (paired)
                                      Text('End your current pair to accept new requests.', style: TextStyle(fontSize: 12, color: c.ink3))
                                    else
                                      Row(
                                        children: [
                                          Expanded(
                                            child: OutlinedButton(
                                              onPressed: () async {
                                                await ApiClient.declinePairRequest(reqId);
                                                await appState.loadNotifications(force: true);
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
