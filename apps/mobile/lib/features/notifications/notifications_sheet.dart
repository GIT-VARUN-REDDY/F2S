import 'dart:async';

import 'package:flutter/material.dart';
import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/push_intent.dart';
import '../../theme/pairzee_theme.dart';
import '../calls/call_alert_access.dart';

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

enum _InboxAction { clear }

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
  unawaited(appState.readNotificationsOnOpen());

  try {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : null,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AnimatedBuilder(
        animation: appState,
        builder: (ctx, _) {
          final c = PairzeeColors.of(ctx);
          if (appState.user?.id != accountId) return const SizedBox.shrink();
          final paired = appState.user?.pairId != null;
          final focusedId = appState.focusedPairRequestId;
          final items = appState.notifications
              .where(
                (row) =>
                    row.type != 'system' || row.data['event'] != 'pair_hangout',
              )
              .toList();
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

          Future<void> clearInbox() async {
            if (updatingInbox ||
                closing ||
                accountId == null ||
                appState.user?.id != accountId) {
              return;
            }
            updatingInbox = true;
            try {
              await appState.clearNotificationInbox();
            } catch (_) {
              if (ctx.mounted && appState.user?.id == accountId) {
                ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                  content: Text('Could not clear notifications. Try again.'),
                ));
              }
            } finally {
              updatingInbox = false;
            }
          }

          return LiquidGlassCard(
            solid: true,
            strong: true,
            radius: 30,
            margin: const EdgeInsets.fromLTRB(6, 8, 6, 6),
            padding: EdgeInsets.fromLTRB(
              14,
              8,
              14,
              8 + MediaQuery.viewPaddingOf(ctx).bottom,
            ),
            child: SizedBox(
              height: MediaQuery.sizeOf(ctx).height * .77,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      height: 4,
                      width: 30,
                      margin: const EdgeInsets.only(bottom: 4),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFE3A6CF), Color(0xFFAF92E9)],
                        ),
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
                            style: Theme.of(ctx).textTheme.headlineMedium,
                          ),
                        ),
                      ),
                      if (items.isNotEmpty)
                        PopupMenuButton<_InboxAction>(
                          tooltip: 'Inbox actions',
                          onSelected: (_) => unawaited(clearInbox()),
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: _InboxAction.clear,
                              child: Text('Clear notifications'),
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
                  Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(2, 2, 2, 6),
                    child: Wrap(
                      key: const ValueKey('notification-inbox-summary'),
                      spacing: 10,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Notifications expire after 24 hours.',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                        if (appState.unreadNotifs > 0)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(color: c.edge),
                              gradient: c.quietGlassGrad,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              child: Text(
                                '${appState.unreadNotifs} unread',
                                style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                                  color: c.ink,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  _AlertSettings(key: ValueKey(accountId)),
                  const SizedBox(height: 8),
                  Expanded(
                    child: items.isEmpty
                        ? _InboxStatus(
                            loading: appState.notificationsLoading,
                            failed: appState.notificationsLoadFailed,
                            onRetry: () =>
                                appState.readNotificationsOnOpen(force: true),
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
                                final freeTogetherLaunch = n.type == 'free_together'
                                    ? PushIntent.parse('/pair', {
                                        ...n.data,
                                        'type': n.type,
                                      })
                                    : null;
                                final freeTogetherUnavailable =
                                    n.type == 'free_together' &&
                                        (freeTogetherLaunch == null ||
                                            freeTogetherLaunch.expired(DateTime.now()) ||
                                            !freeTogetherLaunch.matchesPair(
                                              appState.user?.pairId,
                                            ));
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
                                  title =
                                      '$actorName accepted your pair request';
                                } else if (n.type == 'game_invite') {
                                  title =
                                      '$actorName invited you to ${pairzeeGameMeta(n.data['game'])?.label ?? 'a game'}';
                                } else if (n.type == 'free_together') {
                                  title = freeTogetherUnavailable
                                      ? 'A Free Together moment has ended'
                                      : 'A moment together';
                                } else if (n.type == 'reaction') {
                                  title = n.data['reaction'] == 'heart'
                                      ? '$actorName sent you a heart 💜'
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
                                final (kind, symbol) = switch (n.type) {
                                  'pair_request' ||
                                  'pair_accepted' ||
                                  'unpaired' =>
                                    ('Pairing', Icons.people_outline_rounded),
                                  'game_invite' => (
                                      'Games',
                                      Icons.sports_esports_outlined
                                    ),
                                  'free_together' => (
                                      'Free Together',
                                      Icons.favorite_border_rounded
                                    ),
                                  'chat' => (
                                      'Chat',
                                      Icons.chat_bubble_outline_rounded
                                    ),
                                  'reaction' => (
                                      'Reaction',
                                      Icons.favorite_outline_rounded
                                    ),
                                  'invite_joined' => (
                                      'Invite',
                                      Icons.person_add_alt_outlined
                                    ),
                                  _ => ('Update', Icons.notifications_outlined),
                                };
                                final shape = RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(20),
                                );
                                return Material(
                                  color: c.bg2,
                                  shape: shape,
                                  clipBehavior: Clip.antiAlias,
                                  child: Ink(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(color: focused || n.isUnread
                                          ? c.edgeStrong : c.edge),
                                      gradient: focused || n.isUnread
                                          ? LinearGradient(
                                              begin: Alignment.topLeft,
                                              end: Alignment.bottomRight,
                                              colors: [
                                                c.glassSolid,
                                                Color.alphaBlend(
                                                  c.cross.withValues(alpha: c.isDark ? .20 : .16),
                                                  c.bg2,
                                                ),
                                              ],
                                            )
                                          : c.quietGlassGrad,
                                    ),
                                    child: InkWell(
                                      onTap: gameUnavailable || freeTogetherUnavailable ||
                                              n.type == 'pair_request'
                                          ? null
                                          : () {
                                              if (!close()) return;
                                              final route = switch (n.type) {
                                                'pair_accepted' => '/pair',
                                                'game_invite' => '/pair/games',
                                                'free_together' => '/pair',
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
                                                if (actor == null)
                                                  Container(
                                                    width: 38,
                                                    height: 38,
                                                    decoration: BoxDecoration(
                                                      shape: BoxShape.circle,
                                                      gradient:
                                                          const LinearGradient(
                                                        begin:
                                                            Alignment.topLeft,
                                                        end: Alignment
                                                            .bottomRight,
                                                        colors: [
                                                          Color(0xFFFFE7F5),
                                                          Color(0xFFD8C2FA)
                                                        ],
                                                      ),
                                                    ),
                                                    child: Icon(symbol,
                                                        size: 18,
                                                        color: const Color(
                                                            0xFF492A56)),
                                                  )
                                                else
                                                  AvatarBadge(
                                                    name: actorName,
                                                    photoUrl: actorPhoto,
                                                    size: 38,
                                                  ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        ago.isEmpty
                                                            ? kind
                                                            : '$kind · $ago',
                                                        style: Theme.of(ctx)
                                                            .textTheme
                                                            .labelSmall
                                                            ?.copyWith(
                                                              color: c.ink2,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                            ),
                                                      ),
                                                      const SizedBox(height: 3),
                                                      Text(
                                                        title,
                                                        style:
                                                            Theme.of(ctx)
                                                                .textTheme
                                                                .bodyMedium
                                                                ?.copyWith(
                                                                  color: c.ink,
                                                                  fontWeight: n.isUnread
                                                                      ? FontWeight
                                                                          .w700
                                                                      : FontWeight
                                                                          .w500,
                                                                ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                if (n.isUnread)
                                                  Semantics(
                                                    label:
                                                        'Unread notification',
                                                    child: Container(
                                                      width: 8,
                                                      height: 8,
                                                      decoration: BoxDecoration(
                                                        shape: BoxShape.circle,
                                                        gradient:
                                                            const LinearGradient(
                                                          colors: [
                                                            Color(0xFFD782BC),
                                                            Color(0xFFA17AD7)
                                                          ],
                                                        ),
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
                                            if (n.type == 'free_together') ...[
                                              const SizedBox(height: 6),
                                              Text(
                                                freeTogetherUnavailable
                                                    ? 'This moment is no longer available.'
                                                    : 'View availability in Pair Space',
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
                                                            respond(
                                                                reqId, false),
                                                        child: const Text(
                                                            'Decline'),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Expanded(
                                                      child:
                                                          PairzeeGradientButton(
                                                        height: 48,
                                                        label: 'Accept',
                                                        onPressed: () =>
                                                            respond(
                                                                reqId, true),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                            ],
                                          ],
                                        ),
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
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );
    return LiquidGlassCard(
      radius: 16,
      padding: EdgeInsets.zero,
      child: ExpansionTile(
        expansionAnimationStyle: MediaQuery.disableAnimationsOf(context)
            ? AnimationStyle.noAnimation
            : const AnimationStyle(
                duration: Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
              ),
        shape: shape,
        collapsedShape: shape,
        backgroundColor: Colors.transparent,
        collapsedBackgroundColor: Colors.transparent,
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
        leading: const Icon(Icons.tune_rounded, size: 20),
        title: const Text('Alert settings'),
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .25,
            ),
            child: const SingleChildScrollView(
              child: CallAlertAccess(settingsEntry: true),
            ),
          ),
        ],
      ),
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
      return Center(
        child: Semantics(
          liveRegion: true,
          child: const PairzeeDotLoader(label: 'Loading notifications'),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: LiquidGlassCard(
              radius: 26,
              margin: const EdgeInsets.symmetric(horizontal: 8),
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
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 5),
                  Text(
                    failed
                        ? 'Check your connection and give it another try.'
                        : 'New pair requests and game invites will appear here.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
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
