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

String? _nonEmptyString(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

String? _networkPhoto(Object? value) {
  String? validUrl(Object? raw) {
    final address = _nonEmptyString(raw);
    final uri = address == null ? null : Uri.tryParse(address);
    return uri != null &&
            uri.host.isNotEmpty &&
            (uri.scheme == 'https' || uri.scheme == 'http')
        ? address
        : null;
  }

  // Current API returns a PhotoDTO; the earlier Android contract used a URL.
  if (value is Map) return validUrl(value['thumb']) ?? validUrl(value['url']);
  return validUrl(value);
}

enum _InboxAction { markRead, clear }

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
  var updatingInbox = false;
  // Load without delaying opening; server state still owns all actions.
  unawaited(appState.loadNotifications());

  try {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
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
            if (closing ||
                accountId == null ||
                !pendingActions.add(requestId)) {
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

          Future<void> updateInbox(_InboxAction action) async {
            if (updatingInbox ||
                closing ||
                accountId == null ||
                appState.user?.id != accountId) {
              return;
            }
            updatingInbox = true;
            try {
              switch (action) {
                case _InboxAction.markRead:
                  await appState.markAllNotifsRead();
                case _InboxAction.clear:
                  await ApiClient.clearNotifications();
                  if (appState.user?.id == accountId) {
                    await appState.loadNotifications(force: true);
                  }
              }
            } catch (_) {
              if (ctx.mounted && appState.user?.id == accountId) {
                ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                  content: Text('Could not update your inbox. Try again.'),
                ));
              }
            } finally {
              updatingInbox = false;
            }
          }

          return LiquidGlassCard(
            solid: true,
            radius: 28,
            margin: const EdgeInsets.fromLTRB(8, 8, 8, 8),
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.74,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      height: 4,
                      width: 30,
                      margin: const EdgeInsets.only(bottom: 4),
                      decoration: BoxDecoration(
                        color: c.edgeStrong,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            'Notifications',
                            style: Theme.of(ctx).textTheme.titleLarge,
                          ),
                        ),
                      ),
                      if (items.isNotEmpty)
                        PopupMenuButton<_InboxAction>(
                          tooltip: 'Inbox actions',
                          onSelected: (action) =>
                              unawaited(updateInbox(action)),
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: _InboxAction.markRead,
                              child: Text('Mark all as read'),
                            ),
                            const PopupMenuItem(
                              value: _InboxAction.clear,
                              child: Text('Clear past notifications'),
                            ),
                          ],
                        ),
                      IconButton(
                        tooltip: 'Close notifications',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: close,
                      ),
                    ],
                  ),
                  Text(
                    appState.unreadNotifs == 0
                        ? 'Your Pairzee activity'
                        : '${appState.unreadNotifs} unread',
                    style: TextStyle(color: c.ink2),
                  ),
                  const SizedBox(height: 6),
                  _AlertSettings(key: ValueKey(accountId)),
                  Divider(color: c.edge, height: 14),
                  Expanded(
                    child: items.isEmpty
                        ? _InboxStatus(
                            loading: appState.notificationsLoading,
                            failed: appState.notificationsLoadFailed,
                            onRetry: () =>
                                appState.loadNotifications(force: true),
                          )
                        : RefreshIndicator(
                            onRefresh: () =>
                                appState.loadNotifications(force: true),
                            child: ListView.separated(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.only(bottom: 12),
                              itemCount: items.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 8),
                              itemBuilder: (_, i) {
                                final n = items[i];
                                final actor = n.actor;
                                final actorName =
                                    _nonEmptyString(actor?['name']) ??
                                        'Someone';
                                final actorPhoto =
                                    _networkPhoto(actor?['photo']);
                                final reqId =
                                    _nonEmptyString(n.data['requestId']);
                                final reqMsg =
                                    _nonEmptyString(n.data['message']);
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

                                final hangoutNotice = n.type == 'system' &&
                                    n.data['event'] == 'pair_hangout';
                                final hangoutUnavailable = hangoutNotice &&
                                    (_nonEmptyString(n.data['pairId']) == null ||
                                        n.data['pairId'] != appState.user?.pairId);

                                String title;
                                if (n.type == 'pair_request') {
                                  title = '$actorName asked to pair with you';
                                } else if (n.type == 'pair_accepted') {
                                  title =
                                      '$actorName accepted your pair request';
                                } else if (n.type == 'game_invite') {
                                  title =
                                      '$actorName invited you to ${_gameLabels[n.data['game']] ?? 'a game'}';
                                } else if (n.type == 'reaction') {
                                  title = n.data['reaction'] == 'heart'
                                      ? '$actorName sent you a heart ❤️'
                                      : '$actorName waved at you 👋';
                                } else if (n.type == 'invite_joined') {
                                  title =
                                      '${_nonEmptyString(n.data['inviteeName']) ?? actorName} joined using your invite';
                                } else if (n.type == 'unpaired') {
                                  title = '$actorName ended the pair';
                                } else {
                                  title = _nonEmptyString(n.data['message']) ??
                                      'Pairzee update';
                                }

                                final ago = _timeAgo(n.createdAt);

                                final focused =
                                    focusedId != null && reqId == focusedId;
                                final shape = RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  side: BorderSide(
                                      color: focused ? c.cross : c.edge),
                                );
                                return Material(
                                  color: focused || n.isUnread ? c.bg2 : c.bg,
                                  shape: shape,
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: hangoutUnavailable ||
                                            gameUnavailable ||
                                            n.type == 'pair_request'
                                        ? null
                                        : () {
                                            if (!close()) return;
                                            final route = hangoutNotice ? '/pair' : switch (n.type) {
                                              'pair_accepted' => '/pair',
                                              'game_invite' => '/pair/games',
                                              'chat' => '/pair/chat',
                                              'reaction' ||
                                              'invite_joined' ||
                                              'unpaired' =>
                                                '/discover',
                                              _ => '/profile',
                                            };
                                            appState.handleNotificationRoute(
                                              route,
                                              {...n.data, 'type': n.type},
                                            );
                                          },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 10,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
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
                                                        fontWeight:
                                                            FontWeight.w600,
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
                                                Semantics(
                                                  label: 'Unread notification',
                                                  child: Container(
                                                    width: 8,
                                                    height: 8,
                                                    decoration: BoxDecoration(
                                                      shape: BoxShape.circle,
                                                      color: c.cross,
                                                    ),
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
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 6,
                                              ),
                                              decoration: BoxDecoration(
                                                color: c.glass2,
                                                borderRadius:
                                                    BorderRadius.circular(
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
                                                      child:
                                                          const Text('Decline'),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    child:
                                                        PairzeeGradientButton(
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
                                    ),
                                  ),
                                );
                              },
                            ),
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

class _AlertSettings extends StatelessWidget {
  const _AlertSettings({super.key});

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: EdgeInsets.zero,
      leading: const Icon(Icons.tune_rounded, size: 20),
      title: const Text('Alert settings'),
      children: const [CallAlertAccess(settingsEntry: true)],
    );
  }
}

class _InboxStatus extends StatelessWidget {
  const _InboxStatus({
    required this.loading,
    required this.failed,
    required this.onRetry,
  });

  final bool loading, failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    if (loading) {
      return const Center(
        child: PairzeeDotLoader(label: 'Loading notifications'),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    failed
                        ? Icons.cloud_off_outlined
                        : Icons.notifications_none_rounded,
                    color: c.ink2,
                    size: 32,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    failed
                        ? 'Could not load notifications.'
                        : 'You are all caught up.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c.ink2),
                  ),
                  TextButton(
                    onPressed: onRetry,
                    child: Text(failed ? 'Try again' : 'Check for updates'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
