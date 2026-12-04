import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'api_client.dart';
import 'config.dart';
import 'models.dart';
import 'push_service.dart';
import 'push_intent.dart';
import 'security_guard.dart';

class AppState extends ChangeNotifier {
  AppState({
    Future<UserMe?> Function()? loadCurrentUser,
    Future<PairDto?> Function(String)? loadCurrentPair,
    Future<UserMe> Function(String?)? saveMood,
    Future<({List<NotificationDto> items, int unread})> Function()? loadCurrentNotifications,
  }) : _loadCurrentUser = loadCurrentUser ?? ApiClient.me,
       _loadCurrentPair = loadCurrentPair ?? ApiClient.currentPair,
       _saveMood = saveMood ?? ApiClient.setMood,
       _loadCurrentNotifications = loadCurrentNotifications ?? ApiClient.notifications {
    PushService.onTapRoute = handleNotificationRoute;
    PushService.canShowForeground = _canShowForegroundPush;
  }

  final Future<UserMe?> Function() _loadCurrentUser;
  final Future<PairDto?> Function(String) _loadCurrentPair;
  final Future<({List<NotificationDto> items, int unread})> Function() _loadCurrentNotifications;
  final Future<UserMe> Function(String?) _saveMood;
  int _partnerMoodRevision = 0;
  bool moodSaving = false;
  String? moodSaveError;

  int _pairRevision = 0;
  int _notificationRevision = 0;
  bool pairRefreshing = false;
  String? pairRefreshError;


  bool booted = false;
  ThemeMode themeMode = ThemeMode.light;
  SecurityReport? securityReport;

  UserMe? user;
  PairDto? pair;
  List<NotificationDto> notifications = const [];
  int unreadNotifs = 0;
  PushIntent? _pendingPush;
  bool _pushChatRequested = false;
  bool _pushNotificationsRequested = false;

  bool get pushChatRequested => _pushChatRequested;
  bool get pushNotificationsRequested => _pushNotificationsRequested;

  /// Top-level tab index when signed in & onboarded: 0 = Discover, 1 = Pair Space, 2 = Profile.
  int activeTab = 0;
  /// Sub-tab inside Pair Space: 0 = Games, 1 = Browser, 2 = Draw, 3 = Watch.
  int pairSubTab = 0;
  bool chatSheetOpen = false;
  int unreadChat = 0;
  bool needsDiscoverTutorial = false;

  io.Socket? socket;
  bool socketConnected = false;
  Future<void>? _socketOpening;
  int _socketGeneration = 0;
  Timer? _heartbeatTimer;

  String get currentRouteLabel {
    if (user == null) return '/signin';
    if (!user!.onboarded) return '/onboarding';
    return switch (activeTab) {
      1 => '/pair',
      2 => '/profile',
      _ => '/discover',
    };
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    if (user == null) return;
    unawaited(ApiClient.recordActivity(currentRouteLabel).catchError((_) {}));
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (user == null) return;
      unawaited(ApiClient.recordActivity(currentRouteLabel).catchError((_) {}));
      if (socket != null && socketConnected) {
        socket!.emit('presence:ping');
      }
    });
  }

  // Live incoming signals exposed as broadcast streams so active widgets react immediately.
  // Local session cache only; no chat is written to preferences or disk.
  final _recentChat = <String, ChatMessageDto>{};
  (String, String)? _recentChatScope;

  void _scopeChat() {
    final account = user?.id;
    final pairId = user?.pairId;
    final scope = account == null || pairId == null ? null : (account, pairId);
    if (scope != _recentChatScope) {
      _recentChatScope = scope;
      _recentChat.clear();
      unreadChat = 0;
    }
  }

  List<ChatMessageDto> get recentChat {
    _scopeChat();
    final list = _recentChat.values.toList()..sort((a, b) => a.id.compareTo(b.id));
    return list;
  }

  void rememberChat(ChatMessageDto message) {
    _scopeChat();
    if (_recentChatScope?.$2 != message.pairId) return;
    _recentChat[message.id] = message;
    if (_recentChat.length > 200) _recentChat.remove(_recentChat.keys.first);
  }

  // Only new messages from our current partner can light the nav/chat badges.
  void receiveChatMessage(ChatMessageDto message) {
    _scopeChat();
    final scope = _recentChatScope;
    if (scope == null || scope.$2 != message.pairId) return;
    final alreadyReceived = _recentChat.containsKey(message.id);
    rememberChat(message);
    _chatMsgCtrl.add(message);
    if (!alreadyReceived &&
        !chatSheetOpen &&
        message.senderId != null &&
        message.senderId != scope.$1) {
      unreadChat += 1;
      notifyListeners();
    }
  }

  void forgetChat(String id) {
    _scopeChat();
    _recentChat.remove(id);
  }

  void _resetChatCache() {
    _recentChatScope = null;
    _recentChat.clear();
  }

  final _chatMsgCtrl = StreamController<ChatMessageDto>.broadcast();
  final _chatPatchCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _chatDeleteCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _chatReactCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _typingCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _readCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _emojiCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _gameStateCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _gameClosedCtrl = StreamController<void>.broadcast();
  final _gameInviteCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _gameInviteResolvedCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _boardStrokeCtrl = StreamController<Map<String, dynamic>>.broadcast(sync: true);
  final _boardUndoCtrl = StreamController<Map<String, dynamic>>.broadcast(sync: true);
  final _boardClearCtrl = StreamController<void>.broadcast(sync: true);
  final _watchCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _callIncomingCtrl = StreamController<Map<String, dynamic>>.broadcast();
  Map<String, dynamic>? _pendingIncomingCall;
  Map<String, dynamic>? takeIncomingCall() {
    final pending = _pendingIncomingCall;
    _pendingIncomingCall = null;
    return pending;
  }

  final _callAcceptedCtrl = StreamController<void>.broadcast();
  final _callEndedCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _callSignalCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _callMediaCtrl = StreamController<Map<String, dynamic>>.broadcast();

  Stream<ChatMessageDto> get onChatMessage => _chatMsgCtrl.stream;
  Stream<Map<String, dynamic>> get onChatPatch => _chatPatchCtrl.stream;
  Stream<Map<String, dynamic>> get onChatDelete => _chatDeleteCtrl.stream;
  Stream<Map<String, dynamic>> get onChatReact => _chatReactCtrl.stream;
  Stream<Map<String, dynamic>> get onTyping => _typingCtrl.stream;
  Stream<Map<String, dynamic>> get onRead => _readCtrl.stream;
  Stream<Map<String, dynamic>> get onEmojiBurst => _emojiCtrl.stream;
  Stream<Map<String, dynamic>> get onGameState => _gameStateCtrl.stream;
  Stream<void> get onGameClosed => _gameClosedCtrl.stream;
  Stream<Map<String, dynamic>> get onGameInvite => _gameInviteCtrl.stream;
  Stream<Map<String, dynamic>> get onGameInviteResolved => _gameInviteResolvedCtrl.stream;
  Stream<Map<String, dynamic>> get onBoardStroke => _boardStrokeCtrl.stream;
  Stream<Map<String, dynamic>> get onBoardUndo => _boardUndoCtrl.stream;
  Stream<void> get onBoardClear => _boardClearCtrl.stream;
  Stream<Map<String, dynamic>> get onWatchState => _watchCtrl.stream;
  Stream<Map<String, dynamic>> get onCallIncoming => _callIncomingCtrl.stream;
  Stream<void> get onCallAccepted => _callAcceptedCtrl.stream;
  Stream<Map<String, dynamic>> get onCallEnded => _callEndedCtrl.stream;
  Stream<Map<String, dynamic>> get onCallSignal => _callSignalCtrl.stream;
  Stream<Map<String, dynamic>> get onCallMedia => _callMediaCtrl.stream;

  static const _cachedUserKey = 'pairzee.cached_user';

  bool recoveringSession = false;
  String? sessionError;
  Future<void>? _refreshInProgress;

  Future<void> boot() async {
    UserMe? cached;
    sessionError = null;
    booted = false;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      themeMode = prefs.getString('pairzee.theme_mode') == 'dark'
          ? ThemeMode.dark
          : ThemeMode.light;
      final raw = prefs.getString(_cachedUserKey);
      if (raw != null && raw.isNotEmpty) {
        try {
          cached = UserMe.fromJson(jsonDecode(raw) as Map<String, dynamic>);
        } catch (_) {
          // A bad cache must not prevent a valid session from being restored.
        }
      }
      await AppConfig.load();
      securityReport = await SecurityGuard.verifyAppIntegrity();
      if (!securityReport!.passed) return;
      await ApiClient.loadTokens();
      if (ApiClient.hasSession) {
        user = cached;
        if (cached?.pairId != null && activeTab == 0) activeTab = 1;
        recoveringSession = true;
      }
    } catch (_) {
      sessionError = 'Could not open your saved session. Please try again.';
    } finally {
      booted = true;
      notifyListeners();
    }
    if (securityReport?.passed != true || sessionError != null) return;
    unawaited(PushService.init());
    if (recoveringSession) await refreshSession();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode = mode;
    await AppConfig.saveThemePref(mode == ThemeMode.light ? 'light' : 'dark');
    notifyListeners();
  }

  Future<void> refreshSession() =>
      _refreshInProgress ??= _refreshSession().whenComplete(() => _refreshInProgress = null);

  Future<void> _refreshSession() async {
    recoveringSession = true;
    sessionError = null;
    notifyListeners();
    try {
      final me = await _loadCurrentUser();
      user = me;
      if (me == null) {
        await _discardExpiredSession();
      } else {
        recoveringSession = false;
        notifyListeners();
        // A preferences write failure should not make a valid API session fail.
        unawaited(SharedPreferences.getInstance()
            .then((prefs) => prefs.setString(_cachedUserKey, jsonEncode(me.toCacheJson())))
            .then<void>((_) {}, onError: (Object _) {}));
        unawaited(_syncPushForCurrentAccount());
        await Future.wait([loadPair(), loadNotifications()]);
        if (user?.id != me.id) return;
        if (me.pairId != null && activeTab == 0) activeTab = 1;
        await connectSocket();
        _startHeartbeat();
      }
    } on ApiError catch (error) {
      if (error.statusCode == 401) {
        await _discardExpiredSession();
      } else {
        sessionError = 'Could not reconnect to Pairzee. Check your connection and try again.';
      }
    } catch (_) {
      sessionError = 'Could not reconnect to Pairzee. Check your connection and try again.';
    } finally {
      recoveringSession = false;
      _applyPendingPush();
      notifyListeners();
    }
  }

  Future<void> _syncPushForCurrentAccount() async {
    final accountId = user?.id;
    if (accountId == null || !ApiClient.hasSession) return;
    final generation = _socketGeneration;
    await PushService.syncTokenWithApi(
      scope: '$accountId:$generation',
      stillCurrent: () => user?.id == accountId && _socketGeneration == generation,
    );
  }

  Future<void> onResume() async {
    await Future.wait([_syncPushForCurrentAccount(), refreshPairSpace()]);
  }

  void _clearPushRoute() {
    _pendingPush = null;
    _pushChatRequested = false;
    _pushNotificationsRequested = false;
  }

  Future<void> _discardExpiredSession() async {
    _clearPushRoute();
    _resetChatCache();
    user = null;
    pair = null;
    notifications = const [];
    unreadNotifs = 0;
    unreadChat = 0;
    chatSheetOpen = false;
    activeTab = 0;
    pairSubTab = 0;
    disconnectSocket();
    await ApiClient.clearTokens().catchError((_) {});
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_cachedUserKey);
    } catch (_) {}
  }

  Future<void> refreshPairSpace() async {
    if (user?.onboarded != true || recoveringSession) return;
    await Future.wait([loadPair(), loadNotifications()]);
  }

  void _applyPair(PairDto? next, {bool openPair = false}) {
    final current = user;
    if (current == null) return;
    final changed = current.pairId != next?.id || pair?.id != next?.id;
    if (changed) {
      _resetChatCache();
      unreadChat = 0;
      chatSheetOpen = false;
      _pendingIncomingCall = null;
      _pushChatRequested = false;
      pairSubTab = 0;
    }
    pair = next;
    user = current.withPairId(next?.id);
    if (openPair) activeTab = next == null ? 0 : 1;
    _applyPendingPush();
    pairRefreshing = false;
    pairRefreshError = null;
    if (changed) {
      final saved = user!;
      unawaited(SharedPreferences.getInstance()
          .then((prefs) => prefs.setString(_cachedUserKey, jsonEncode(saved.toCacheJson())))
          .then<void>((_) {}, onError: (Object _) {}));
    }
    notifyListeners();
  }

  Future<void> loadPair() async {
    final account = user;
    if (account == null) return;
    final revision = ++_pairRevision;
    final moodRevision = _partnerMoodRevision;
    final session = _socketGeneration;
    bool current() => user?.id == account.id && session == _socketGeneration && revision == _pairRevision;
    pairRefreshing = true;
    pairRefreshError = null;
    notifyListeners();
    try {
      final updated = await _loadCurrentPair(account.id);
      if (!current()) return;
      final live = pair;
      if (updated != null &&
          live != null &&
          moodRevision != _partnerMoodRevision &&
          updated.id == live.id &&
          updated.partner.id == live.partner.id) {
        // The request may have read before a newer room event arrived.
        final latestMood = live.partner.mood;
        _applyPair(updated.copyWith(
          partner: updated.partner.copyWith(
            mood: latestMood,
            clearMood: latestMood == null,
          ),
        ));
      } else {
        _applyPair(updated);
      }
    } catch (_) {
      if (!current()) return;
      pairRefreshing = false;
      pairRefreshError = 'Could not refresh Pair Space. Try again.';
      notifyListeners();
    }
  }

  Future<void> loadNotifications() async {
    final accountId = user?.id;
    if (accountId == null) return;
    final revision = ++_notificationRevision;
    final session = _socketGeneration;
    try {
      final res = await _loadCurrentNotifications();
      if (user?.id != accountId || session != _socketGeneration || revision != _notificationRevision) return;
      notifications = res.items;
      unreadNotifs = res.unread;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> markAllNotifsRead() async {
    await ApiClient.markNotificationsRead();
    _notificationRevision++;
    unreadNotifs = 0;
    notifications = notifications
        .map((n) => NotificationDto(id: n.id, type: n.type, readAt: DateTime.now().toIso8601String(), createdAt: n.createdAt, actor: n.actor, data: n.data))
        .toList();
    notifyListeners();
  }

  void setTab(int idx) {
    activeTab = idx;
    notifyListeners();
    if (user != null) {
      unawaited(ApiClient.recordActivity(currentRouteLabel).catchError((_) {}));
    }
  }

  void setPairSubTab(int idx) {
    pairSubTab = idx;
    notifyListeners();
  }

  void setChatOpen(bool open) {
    _scopeChat();
    chatSheetOpen = open;
    if (open) unreadChat = 0;
    notifyListeners();
  }

  void setUser(UserMe next) {
    user = next;
    notifyListeners();
    SharedPreferences.getInstance().then((p) => p.setString(_cachedUserKey, jsonEncode(next.toCacheJson())));
  }

  Future<void> setMoodOptimistic(String? nextMood) async {
    final account = user;
    if (account == null || moodSaving || account.mood == nextMood) return;
    final session = _socketGeneration;
    bool current() => user?.id == account.id && session == _socketGeneration;
    moodSaving = true;
    moodSaveError = null;
    user = account.withMood(nextMood);
    notifyListeners();
    try {
      final saved = await _saveMood(nextMood);
      // Only apply the mood; don't replace newer pair, profile or account state.
      if (current()) setUser(user!.withMood(saved.mood));
    } catch (_) {
      if (current()) {
        user = user!.withMood(account.mood);
        moodSaveError = 'Could not update your mood. Try again.';
      }
    } finally {
      if (current()) {
        moodSaving = false;
        notifyListeners();
      }
    }
  }

  @visibleForTesting
  void receivePartnerMood(Object? raw) {
    final current = pair;
    if (current == null ||
        raw is! Map ||
        raw['userId'] != current.partner.id ||
        !raw.containsKey('mood')) {
      return;
    }
    final mood = raw['mood'];
    if (mood != null && mood is! String) return;
    _partnerMoodRevision++;
    if (mood == current.partner.mood) return;
    pair = current.copyWith(
      partner: current.partner.copyWith(
        mood: mood as String?,
        clearMood: mood == null,
      ),
    );
    notifyListeners();
  }

  bool _canShowForegroundPush(Map<String, dynamic> data) {
    final account = user;
    if (account == null || account.dnd || !ApiClient.hasSession) return false;
    final recipient = data['recipientId'];
    if (recipient is String && recipient != account.id) return false;
    final pairId = data['pairId'];
    if (pairId is String && pairId != account.pairId) return false;
    return !(chatSheetOpen && data['type'] == 'chat');
  }

  void handleNotificationRoute(String url, Map<String, dynamic> data) {
    final intent = PushIntent.parse(url, data);
    if (intent == null || intent.expired(DateTime.now())) return;
    // Firebase may deliver its launch payload before authentication and pair
    // restoration. Retain it in memory and apply only to the verified session.
    _pendingPush = intent;
    if (_applyPendingPush()) notifyListeners();
  }

  bool _applyPendingPush() {
    final intent = _pendingPush;
    if (intent == null) return false;
    final account = user;
    if (intent.expired(DateTime.now()) ||
        (account != null && !intent.matchesAccount(account.id))) {
      _pendingPush = null;
      return false;
    }
    if (!booted || recoveringSession || sessionError != null || account == null ||
        !account.onboarded) {
      return false;
    }
    if (!intent.matchesPair(account.pairId)) {
      _pendingPush = null;
      return false;
    }
    if (intent.destination == PushDestination.chat && account.pairId != null &&
        pair?.id != account.pairId) {
      return false;
    }
    _pendingPush = null;
    _pushChatRequested = false;
    _pushNotificationsRequested = false;
    switch (intent.destination) {
      case PushDestination.discover:
        activeTab = 0;
      case PushDestination.pair:
        activeTab = 1;
      case PushDestination.chat:
        activeTab = 1;
        _pushChatRequested = pair != null && !chatSheetOpen;
      case PushDestination.games:
        activeTab = 1;
        pairSubTab = 0;
      case PushDestination.profile:
        activeTab = 2;
      case PushDestination.notifications:
        _pushNotificationsRequested = true;
    }
    return true;
  }

  bool takePushChatRequest() {
    if (!_pushChatRequested || pair == null || activeTab != 1) return false;
    _pushChatRequested = false;
    return !chatSheetOpen;
  }

  bool takePushNotificationsRequest() {
    if (!_pushNotificationsRequested) return false;
    _pushNotificationsRequested = false;
    return true;
  }

  bool get drawConnected => socketConnected && socket?.connected == true;

  Future<List<Map<String, dynamic>>> syncDrawBoard() async {
    final activeSocket = socket;
    if (!drawConnected || activeSocket == null) throw StateError('Draw is offline');
    final response = Completer<List<Map<String, dynamic>>>();
    activeSocket.emitWithAck('board:sync', null, ack: (raw) {
      if (response.isCompleted) return;
      if (raw is! Map || raw['ok'] != true || raw['data'] is! List) {
        response.completeError(StateError('Could not restore Draw'));
      } else {
        try {
          response.complete((raw['data'] as List).map((value) =>
              Map<String, dynamic>.from(value as Map)).toList());
        } catch (error, stack) {
          response.completeError(error, stack);
        }
      }
    });
    final snapshot = await response.future.timeout(const Duration(seconds: 6));
    if (socket != activeSocket || !drawConnected) throw StateError('Draw connection changed');
    return snapshot;
  }

  bool sendDrawEvent(String event, [Map<String, dynamic>? payload]) {
    final activeSocket = socket;
    if (!drawConnected || activeSocket == null) return false;
    activeSocket.emit(event, payload);
    return true;
  }

  Future<void> connectSocket() {
    if (user == null || socketConnected || socket?.active == true) return Future.value();
    return _socketOpening ??= _connectSocket().whenComplete(() => _socketOpening = null);
  }

  Future<void> _connectSocket() async {
    final generation = _socketGeneration;
    try {
      final token = await ApiClient.socketToken();
      if (token.isEmpty || generation != _socketGeneration || user == null) return;
      final existing = socket;
      if (existing != null) {
        existing.auth = {'token': token};
        existing.connect();
        return;
      }

      final s = io.io(
        AppConfig.apiUrl,
        io.OptionBuilder()
            .setTransports(['websocket'])
            .disableAutoConnect()
            .enableForceNew()
            .setAuth({'token': token})
            .enableReconnection()
            .setReconnectionDelayMax(5000)
            .build(),
      );

      var refreshingSocketToken = false;
      var rejectedHandshakeRetries = 0;
      var connectedBefore = false;
      s.onConnect((_) {
        if (socket != s) return;
        rejectedHandshakeRetries = 0;
        socketConnected = true;
        s.emit('presence:ping');
        notifyListeners();
        if (connectedBefore || pair != null) unawaited(refreshPairSpace());
        connectedBefore = true;
      });
      s.onDisconnect((_) {
        if (socket != s) return;
        socketConnected = false;
        notifyListeners();
      });
      s.on('connect_error', (_) async {
        if (socket != s || refreshingSocketToken) return;
        final wasRejected = !s.active;
        if (wasRejected && rejectedHandshakeRetries >= 2) return;
        if (wasRejected) rejectedHandshakeRetries++;
        refreshingSocketToken = true;
        try {
          final fresh = await ApiClient.socketToken();
          if (socket != s || fresh.isEmpty) return;
          s.auth = {'token': fresh};
          // Socket.IO skips automatic retries after middleware rejects the handshake.
          if (!s.active) s.connect();
        } catch (_) {
          // The game screen keeps a visible manual retry while disconnected.
        } finally {
          refreshingSocketToken = false;
        }
      });

      s.on('presence:update', (raw) {
        if (raw is Map && pair != null && raw['userId'] == pair!.partner.id) {
          pair = pair!.copyWith(
            partner: pair!.partner.copyWith(isOnline: raw['online'] == true),
          );
          notifyListeners();
        }
      });

      s.on('partner:mood', (raw) {
        if (socket == s) receivePartnerMood(raw);
      });

      s.on('pair:started', (raw) {
        final account = user;
        if (socket != s || raw is! Map<String, dynamic> || account == null) return;
        _pairRevision++;
        _applyPair(PairDto.fromJson(raw, account.id), openPair: true);
      });

      s.on('pair:ended', (_) {
        if (socket != s || user == null) return;
        _pairRevision++;
        _applyPair(null, openPair: true);
      });

      s.on('pair:stats', (raw) {
        if (raw is Map<String, dynamic> && pair != null && user != null) {
          pair = pair!.copyWith(stats: PairStatsDto.fromJson(raw, user!.id, pair!.partner.id));
          notifyListeners();
        }
      });

      s.on('notification:new', (raw) {
        if (socket == s && raw is Map<String, dynamic>) {
          _notificationRevision++;
          final n = NotificationDto.fromJson(raw);
          notifications = [n, ...notifications];
          unreadNotifs += 1;
          notifyListeners();

          // In Firebase builds the same event arrives through FCM.
          if (!PushService.fcmReady && !(user?.dnd ?? false)) {
            final actorName = (n.actor?['name'] as String?) ?? 'Someone';
            if (n.type == 'pair_request') {
              unawaited(PushService.showLocal(
                title: '$actorName wants to pair with you',
                body: (n.data['message'] as String?) ?? 'Tap to respond.',
                channelId: 'pair_requests',
                payload: const {'url': '/discover'},
              ));
            } else if (n.type == 'reaction') {
              final isHeart = n.data['reaction'] == 'heart';
              unawaited(PushService.showLocal(
                title: isHeart ? '$actorName sent you a heart' : '$actorName waved at you',
                body: 'Open Discover to view.',
                channelId: 'reactions',
                payload: const {'url': '/discover'},
              ));
            } else if (n.type == 'pair_accepted') {
              unawaited(PushService.showLocal(
                title: "It's a pair!",
                body: '$actorName accepted your pair request.',
                channelId: 'pair_requests',
                payload: const {'url': '/pair'},
              ));
            }
          }
        }
      });

      s.on('chat:message', (raw) {
        if (socket == s && raw is Map<String, dynamic>) {
          receiveChatMessage(ChatMessageDto.fromJson(raw));
        }
      });
      s.on('chat:message:patch', (raw) {
        if (raw is Map<String, dynamic>) _chatPatchCtrl.add(raw);
      });
      s.on('chat:message:update', (raw) {
        if (raw is Map<String, dynamic>) {
          final message = ChatMessageDto.fromJson(raw);
          rememberChat(message);
          _chatMsgCtrl.add(message);
        }
      });
      s.on('chat:message:delete', (raw) {
        if (raw is Map<String, dynamic>) {
          if (raw['id'] case final String id) forgetChat(id);
          _chatDeleteCtrl.add(raw);
        }
      });
      s.on('chat:message:react', (raw) {
        if (raw is Map<String, dynamic>) _chatReactCtrl.add(raw);
      });
      s.on('chat:typing', (raw) {
        if (raw is Map<String, dynamic>) _typingCtrl.add(raw);
      });
      s.on('chat:read', (raw) {
        if (raw is Map<String, dynamic>) _readCtrl.add(raw);
      });
      s.on('emoji:burst', (raw) {
        if (raw is Map<String, dynamic>) _emojiCtrl.add(raw);
      });

      s.on('game:state', (raw) {
        if (raw is Map<String, dynamic>) _gameStateCtrl.add(raw);
      });
      s.on('game:closed', (_) => _gameClosedCtrl.add(null));
      s.on('game:invite', (raw) {
        if (raw is Map<String, dynamic>) _gameInviteCtrl.add(raw);
      });
      s.on('game:invite:resolved', (raw) {
        if (raw is Map<String, dynamic>) _gameInviteResolvedCtrl.add(raw);
      });

      s.on('board:stroke', (raw) {
        if (socket == s && raw is Map<String, dynamic>) _boardStrokeCtrl.add(raw);
      });
      s.on('board:undo', (raw) {
        if (socket == s && raw is Map<String, dynamic>) _boardUndoCtrl.add(raw);
      });
      s.on('board:clear', (_) { if (socket == s) _boardClearCtrl.add(null); });
      s.on('watch:state', (raw) {
        if (raw is Map<String, dynamic>) _watchCtrl.add(raw);
      });

      s.on('call:incoming', (raw) {
        if (raw is Map<String, dynamic>) {
          _pendingIncomingCall = raw;
          _callIncomingCtrl.add(raw);
        }
      });
      s.on('call:accepted', (_) => _callAcceptedCtrl.add(null));
      s.on('call:ended', (raw) {
        _pendingIncomingCall = null;
        if (raw is Map<String, dynamic>) _callEndedCtrl.add(raw);
      });
      s.on('call:signal', (raw) {
        if (raw is Map<String, dynamic>) _callSignalCtrl.add(raw);
      });
      s.on('call:media', (raw) {
        if (raw is Map<String, dynamic>) _callMediaCtrl.add(raw);
      });

      socket = s;
      s.connect();
    } catch (_) {}
  }

  void disconnectSocket() {
    _socketGeneration++;
    moodSaving = false;
    moodSaveError = null;
    pairRefreshing = false;
    pairRefreshError = null;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    final old = socket;
    socket = null;
    socketConnected = false;
    old?.dispose();
  }

  Future<void> logout() async {
    _resetChatCache();
    _pendingIncomingCall = null;
    disconnectSocket();
    _clearPushRoute();
    await ApiClient.logout(fcmToken: PushService.currentToken);
    user = null;
    pair = null;
    notifications = const [];
    unreadNotifs = 0;
    unreadChat = 0;
    chatSheetOpen = false;
    activeTab = 0;
    needsDiscoverTutorial = false;
    SharedPreferences.getInstance().then((p) => p.remove(_cachedUserKey));
    notifyListeners();
  }

  Future<void> deleteAccount(String? password) async {
    _resetChatCache();
    _pendingIncomingCall = null;
    _clearPushRoute();
    await ApiClient.deleteAccount(password);
    disconnectSocket();
    user = null;
    pair = null;
    notifications = const [];
    unreadNotifs = 0;
    unreadChat = 0;
    chatSheetOpen = false;
    activeTab = 0;
    needsDiscoverTutorial = false;
    SharedPreferences.getInstance().then((p) => p.remove(_cachedUserKey));
    notifyListeners();
  }
}

