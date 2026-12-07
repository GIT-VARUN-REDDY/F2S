import 'dart:async';

import 'package:flutter/material.dart';
import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../core/push_intent.dart';
import '../../theme/pairzee_theme.dart';
import '../calls/call_alert_access.dart';

const _gameLabels = {
  'tictactoe': 'Tic-Tac-Toe',
  'connect4': 'Connect 4',
  'chess': 'Chess',
  'pong': 'Pong',
  'reversi': 'Reversi',
  'checkers': 'Checkers',
  'dots': 'Dots & Boxes',
  'mancala': 'Mancala',
  'battleship': 'Battleship',
};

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

Future<void> showNotificationsSheet(
  BuildContext context,
  AppState appState,
) async {
  // Share the gate between the navbar, local notifications, and FCM taps.
  if (appState.notificationsSheetOpen) return;
  appState.notificationsSheetOpen = true;
  final accountId = appState.user?.id;
  var closing = false;
  final pendingActions = <String>{};
  // Load without delaying opening; server state still owns all actions.
  unawaited(appState.loadNotifications());

  try {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AnimatedBuilder(
        animation: appState,
        builder: (ctx, _) {
          final c = PairzeeColors.of(ctx);
          if (appState.user?.id != accountId) return const SizedBox.shrink();
          final paired = appState.user?.pairId != null;
          final focusedId = appState.focusedPairRequestId;
          final items = appState.notifications.toList();
          if (focusedId != null) {
            final index = items.indexWhere(
              (row) =>
                  row.type == 'pair_request' &&
                  row.data['requestId'] == focusedId,
            );
            if (index > 0) items.insert(0, items.removeAt(index));
          }
          bool close() {
            if (closing ||
                !ctx.mounted ||
                ModalRoute.of(ctx)?.isCurrent != true) {
              return false;
            }
            closing = true;
            Navigator.of(ctx).pop();
            return true;
          }

          Future<void> respond(String requestId, bool accept) async {
            if (closing || accountId == null || !pendingActions.add(requestId)) {
              return;
            }
            try {
              if (accept) {
                await ApiClient.acceptPairRequest(requestId, accountId);
                if (appState.user?.id != accountId) return;
                await appState.refreshSession();
                if (appState.user?.id != accountId) return;
                close();
                if (appState.user?.pairId != null) {
                  appState.handleNotificationRoute('/pair', const {});
                }
              } else {
                await ApiClient.declinePairRequest(requestId);
              }
            } catch (_) {
              if (ctx.mounted && appState.user?.id == accountId) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(
                    content: Text('Could not respond to this request.'),
                  ),
                );
              }
            } finally {
              pendingActions.remove(requestId);
              if (appState.user?.id == accountId) {
                unawaited(appState.loadNotifications(force: true));
              }
            }
          }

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
                      Expanded(
                        child: Text(
                          'Notifications',
                          style: Theme.of(ctx).textTheme.headlineMedium,
                        ),
                      ),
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
                          child: Text(
                            'Clear',
                            style: TextStyle(color: c.danger),
                          ),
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
                                ? const PairzeeDotLoader(
                                    label: 'Loading notifications',
                                  )
                                : appState.notificationsLoadFailed
                                ? Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Text(
                                        'Could not load notifications.',
                                      ),
                                      TextButton(
                                        onPressed: appState.loadNotifications,
                                        child: const Text('Try again'),
                                      ),
                                    ],
                                  )
                                : Text(
                                    'You are all caught up.',
                                    style: TextStyle(color: c.ink3),
                                  ),
                          )
                        : ListView.separated(
                            itemCount: items.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final n = items[i];
                              final actor = n.actor;
                              final actorName =
                                  (actor?['name'] as String?) ?? 'Someone';
                              final actorPhoto = actor?['photo'] as String?;
                              final reqId = n.data['requestId'] as String?;
                              final reqMsg = n.data['message'] as String?;
                              final launch = n.type == 'game_invite'
                                  ? PushIntent.parse('/pair/games', {
                                      ...n.data,
                                      'type': n.type,
                                    })
                                  : null;
                              final gameUnavailable =
                                  n.type == 'game_invite' &&
                                  (launch == null ||
                                      launch.gameInviteId == null ||
                                      launch.expired(DateTime.now()) ||
                                      !launch.matchesPair(
                                        appState.user?.pairId,
                                      ));

                              String title;
                              if (n.type == 'pair_request') {
                                title = '$actorName asked to pair with you';
                              } else if (n.type == 'pair_accepted') {
                                title = '$actorName accepted your pair request';
                              } else if (n.type == 'game_invite') {
                                title =
                                    '$actorName invited you to ${_gameLabels[n.data['game']] ?? 'a game'}';
                              } else if (n.type == 'reaction') {
                                title = n.data['reaction'] == 'heart'
                                    ? '$actorName sent you a heart ❤️'
                                    : '$actorName waved at you 👋';
                              } else if (n.type == 'invite_joined') {
                                title =
                                    '${n.data['inviteeName'] ?? actorName} joined using your invite';
                              } else if (n.type == 'unpaired') {
                                title = '$actorName ended the pair';
                              } else {
                                title =
                                    (n.data['message'] as String?) ??
                                    'Pairzee update';
                              }

                              final ago = _timeAgo(n.createdAt);

                              return LiquidGlassCard(
                                padding: const EdgeInsets.all(12),
                                radius: 18,
                                strong:
                                    n.isUnread ||
                                    (focusedId != null && reqId == focusedId),
                                onTap:
                                    gameUnavailable || n.type == 'pair_request'
                                    ? null
                                    : () {
                                        if (!close()) return;
                                        final route = switch (n.type) {
                                          'pair_accepted' => '/pair',
                                          'game_invite' => '/pair/games',
                                          'chat' => '/pair/chat',
                                          'reaction' ||
                                          'invite_joined' ||
                                          'unpaired' => '/discover',
                                          _ => '/profile',
                                        };
                                        appState.handleNotificationRoute(
                                          route,
                                          {...n.data, 'type': n.type},
                                        );
                                      },
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        AvatarBadge(
                                          name: actorName,
                                          photoUrl: actorPhoto,
                                          size: 38,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                title,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              if (ago.isNotEmpty)
                                                Text(
                                                  ago,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: c.ink3,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        if (n.isUnread)
                                          Container(
                                            width: 8,
                                            height: 8,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              gradient: c.brandGrad,
                                            ),
                                          ),
                                      ],
                                    ),
                                    if (n.type == 'game_invite') ...[
                                      const SizedBox(height: 6),
                                      Text(
                                        gameUnavailable
                                            ? 'Invite expired or unavailable'
                                            : 'Open invite in Games',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: c.ink3,
                                        ),
                                      ),
                                    ],
                                    if (n.type == 'pair_request' &&
                                        reqMsg != null &&
                                        reqMsg.trim().isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: c.glass2,
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: Text(
                                          '“$reqMsg”',
                                          style: TextStyle(
                                            color: c.ink2,
                                            fontStyle: FontStyle.italic,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ),
                                    ],
                                    if (n.type == 'pair_request' &&
                                        reqId != null) ...[
                                      const SizedBox(height: 10),
                                      if (paired)
                                        Text(
                                          'End your current pair to accept new requests.',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: c.ink3,
                                          ),
                                        )
                                      else
                                        Row(
                                          children: [
                                            Expanded(
                                              child: OutlinedButton(
                                                onPressed: () =>
                                                    respond(reqId, false),
                                                child: const Text('Decline'),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: PairzeeGradientButton(
                                                height: 40,
                                                label: 'Accept',
                                                onPressed: () =>
                                                    respond(reqId, true),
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
  } finally {
    appState.notificationsSheetOpen = false;
    if (appState.user?.id == accountId) appState.focusedPairRequestId = null;
  }
}
