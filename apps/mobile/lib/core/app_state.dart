import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'api_client.dart';
import 'config.dart';
import 'models.dart';
import 'push_service.dart';
import 'security_guard.dart';

class AppState extends ChangeNotifier {
  AppState() {
    PushService.onTapRoute = handleNotificationRoute;
  }

  bool booted = false;
  ThemeMode themeMode = ThemeMode.light;
  SecurityReport? securityReport;

  UserMe? user;
  PairDto? pair;
  List<NotificationDto> notifications = const [];
  int unreadNotifs = 0;

  /// Top-level tab index when signed in & onboarded: 0 = Discover, 1 = Pair Space, 2 = Profile.
  int activeTab = 0;
  /// Sub-tab inside Pair Space: 0 = Games, 1 = Browser, 2 = Draw, 3 = Watch.
  int pairSubTab = 0;
  bool chatSheetOpen = false;
  int unreadChat = 0;
  bool needsDiscoverTutorial = false;

  io.Socket? socket;
  bool socketConnected = false;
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
  final _boardStrokeCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _boardUndoCtrl = StreamController<Map<String, dynamic>>.broadcast();
  final _boardClearCtrl = StreamController<void>.broadcast();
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

  Future<void> boot() async {
    try {
      final prefs = await SharedPreferences.getInstance().timeout(const Duration(milliseconds: 300));
      final t = prefs.getString('pairzee.theme_mode');
      themeMode = t == 'dark' ? ThemeMode.dark : ThemeMode.light;
      final raw = prefs.getString(_cachedUserKey);
      if (raw != null && raw.isNotEmpty) {
        try {
          user = UserMe.fromJson(jsonDecode(raw) as Map<String, dynamic>);
          if (user?.pairId != null && activeTab == 0) activeTab = 1;
        } catch (_) {}
      }
    } catch (_) {
      // Never block opening frame if storage is slow.
    } finally {
      booted = true;
      notifyListeners();
    }

    // Load Keystore tokens, integrity check, FCM, and live session in the background.
    unawaited(_backgroundBoot());
  }

  Future<void> _backgroundBoot() async {
    await AppConfig.load().catchError((_) {});
    await ApiClient.loadTokens();
    final sec = await SecurityGuard.verifyAppIntegrity();
    securityReport = sec;
    if (!sec.passed) {
      notifyListeners();
      return;
    }
    unawaited(PushService.init());
    if (ApiClient.hasSession) {
      await refreshSession();
    } else if (user != null) {
      // Cached user existed but Keystore has no valid token -> return cleanly to Auth.
      user = null;
      pair = null;
      notifyListeners();
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode = mode;
    await AppConfig.saveThemePref(mode == ThemeMode.light ? 'light' : 'dark');
    notifyListeners();
  }

  Future<void> refreshSession() async {
    try {
      final me = await ApiClient.me();
      user = me;
      final prefs = await SharedPreferences.getInstance();
      if (me != null) {
        await prefs.setString(_cachedUserKey, jsonEncode(me.toCacheJson()));
        unawaited(PushService.syncTokenWithApi());
        await Future.wait([
          loadPair(),
          loadNotifications(),
        ]);
        if (me.pairId != null && activeTab == 0) {
          activeTab = 1;
        }
        _startHeartbeat();
        await connectSocket();
      } else {
        await prefs.remove(_cachedUserKey);
        disconnectSocket();
      }
    } catch (_) {
      user = null;
      pair = null;
      disconnectSocket();
    }
    notifyListeners();
  }

  Future<void> loadPair() async {
    if (user == null || user!.pairId == null) {
      pair = null;
      notifyListeners();
      return;
    }
    try {
      pair = await ApiClient.currentPair(user!.id);
    } catch (_) {
      pair = null;
    }
    notifyListeners();
  }

  Future<void> loadNotifications() async {
    if (user == null) return;
    try {
      final res = await ApiClient.notifications();
      notifications = res.items;
      unreadNotifs = res.unread;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> markAllNotifsRead() async {
    await ApiClient.markNotificationsRead();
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
    final cur = user;
    if (cur == null) return;
    final prevMood = cur.mood;
    user = cur.withMood(nextMood);
    notifyListeners();
    try {
      final saved = await ApiClient.setMood(nextMood);
      setUser(saved);
    } catch (_) {
      if (user != null) {
        user = user!.withMood(prevMood);
        notifyListeners();
      }
    }
  }

  void handleNotificationRoute(String url, Map<String, dynamic> data) {
    if (user == null || !user!.onboarded) return;
    if (url.startsWith('/pair')) {
      activeTab = 1;
    } else if (url.startsWith('/profile')) {
      activeTab = 2;
    } else {
      activeTab = 0;
    }
    notifyListeners();
  }

  Future<void> connectSocket() async {
    if (user == null || socket != null) return;
    try {
      final token = await ApiClient.socketToken();
      if (token.isEmpty) return;

      final s = io.io(
        AppConfig.apiUrl,
        io.OptionBuilder()
            .setTransports(['websocket'])
            .setAuth({'token': token})
            .enableReconnection()
            .setReconnectionDelayMax(5000)
            .build(),
      );

      s.onConnect((_) {
        socketConnected = true;
        s.emit('presence:ping');
        notifyListeners();
      });
      s.onDisconnect((_) {
        socketConnected = false;
        notifyListeners();
      });
      s.on('connect_error', (_) async {
        try {
          final fresh = await ApiClient.socketToken();
          s.auth = {'token': fresh};
        } catch (_) {}
      });

      s.on('presence:update', (raw) {
        if (raw is Map && pair != null && raw['userId'] == pair!.partner.id) {
          pair = pair!.copyWith(
            partner: pair!.partner.copyWith(isOnline: raw['online'] == true),
          );
          notifyListeners();
        }
      });

      s.on('mood:update', (raw) {
        if (raw is Map && pair != null && raw['userId'] == pair!.partner.id) {
          pair = pair!.copyWith(partner: pair!.partner.copyWith(mood: raw['mood'] as String?));
          notifyListeners();
        }
      });

      s.on('pair:started', (raw) {
        if (raw is Map<String, dynamic> && user != null) {
          pair = PairDto.fromJson(raw, user!.id);
          user = UserMe(
            id: user!.id,
            email: user!.email,
            name: user!.name,
            role: user!.role,
            onboarded: user!.onboarded,
            discoverable: user!.discoverable,
            dnd: user!.dnd,
            hasPassword: user!.hasPassword,
            inviteCode: user!.inviteCode,
            verificationStatus: user!.verificationStatus,
            dob: user!.dob,
            gender: user!.gender,
            lookingFor: user!.lookingFor,
            interests: user!.interests,
            bio: user!.bio,
            city: user!.city,
            photos: user!.photos,
            mood: user!.mood,
            pairId: pair!.id,
            lat: user!.lat,
            lng: user!.lng,
          );
          activeTab = 1;
          notifyListeners();
        }
      });

      s.on('pair:ended', (_) {
        _pendingIncomingCall = null;
        pair = null;
        if (user != null) {
          user = UserMe(
            id: user!.id,
            email: user!.email,
            name: user!.name,
            role: user!.role,
            onboarded: user!.onboarded,
            discoverable: user!.discoverable,
            dnd: user!.dnd,
            hasPassword: user!.hasPassword,
            inviteCode: user!.inviteCode,
            verificationStatus: user!.verificationStatus,
            dob: user!.dob,
            gender: user!.gender,
            lookingFor: user!.lookingFor,
            interests: user!.interests,
            bio: user!.bio,
            city: user!.city,
            photos: user!.photos,
            mood: user!.mood,
            pairId: null,
            lat: user!.lat,
            lng: user!.lng,
          );
        }
        activeTab = 0;
        notifyListeners();
      });

      s.on('pair:stats', (raw) {
        if (raw is Map<String, dynamic> && pair != null && user != null) {
          pair = pair!.copyWith(stats: PairStatsDto.fromJson(raw, user!.id, pair!.partner.id));
          notifyListeners();
        }
      });

      s.on('notification:new', (raw) {
        if (raw is Map<String, dynamic>) {
          final n = NotificationDto.fromJson(raw);
          notifications = [n, ...notifications];
          unreadNotifs += 1;
          notifyListeners();

          if (!(user?.dnd ?? false)) {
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
        if (raw is Map<String, dynamic>) {
          final m = ChatMessageDto.fromJson(raw);
          _chatMsgCtrl.add(m);
          if (!chatSheetOpen && m.senderId != null && m.senderId != user?.id) {
            unreadChat += 1;
            notifyListeners();
          }
        }
      });
      s.on('chat:message:patch', (raw) {
        if (raw is Map<String, dynamic>) _chatPatchCtrl.add(raw);
      });
      s.on('chat:message:update', (raw) {
        if (raw is Map<String, dynamic>) _chatMsgCtrl.add(ChatMessageDto.fromJson(raw));
      });
      s.on('chat:message:delete', (raw) {
        if (raw is Map<String, dynamic>) _chatDeleteCtrl.add(raw);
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
        if (raw is Map<String, dynamic>) _boardStrokeCtrl.add(raw);
      });
      s.on('board:undo', (raw) {
        if (raw is Map<String, dynamic>) _boardUndoCtrl.add(raw);
      });
      s.on('board:clear', (_) => _boardClearCtrl.add(null));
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
    } catch (_) {}
  }

  void disconnectSocket() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    socket?.dispose();
    socket = null;
    socketConnected = false;
  }

  Future<void> logout() async {
    _pendingIncomingCall = null;
    disconnectSocket();
    await ApiClient.logout(fcmToken: PushService.currentToken);
    user = null;
    pair = null;
    notifications = const [];
    unreadNotifs = 0;
    unreadChat = 0;
    activeTab = 0;
    needsDiscoverTutorial = false;
    SharedPreferences.getInstance().then((p) => p.remove(_cachedUserKey));
    notifyListeners();
  }

  Future<void> deleteAccount(String? password) async {
    _pendingIncomingCall = null;
    await ApiClient.deleteAccount(password);
    disconnectSocket();
    user = null;
    pair = null;
    notifications = const [];
    unreadNotifs = 0;
    unreadChat = 0;
    activeTab = 0;
    needsDiscoverTutorial = false;
    SharedPreferences.getInstance().then((p) => p.remove(_cachedUserKey));
    notifyListeners();
  }
}

