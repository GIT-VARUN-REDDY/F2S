import 'dart:async';
import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'push_intent.dart';
import 'activity_retention.dart';
import 'api_client.dart';
import 'push_registration.dart';
import 'native_call_bridge.dart';

@pragma('vm:entry-point')
Future<void> pairzeeFcmBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp();
    await NativeCallBridge.receive(message.data);
  } catch (_) {
    // Firebase options absent until google-services.json is bundled.
  }
}

class PushService {
  static final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();
  static bool _fcmReady = false;
  static Future<void>? _localInitialization;
  static Future<bool?>? _permissionRequest;
  static final Set<String> _recentForegroundEvents = <String>{};
  static final _registration = PushRegistration(
    initialize: _init,
    hasSession: () => ApiClient.hasSession,
    loadToken: () => FirebaseMessaging.instance.getToken(),
    register: (token) => ApiClient.registerFcmToken(
      token,
      nativeCallUi: NativeCallBridge.enrolled,
      privateChatPreview: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
    ),
  );
  static void Function(String url, Map<String, dynamic> data)? onTapRoute;
  static bool Function(Map<String, dynamic> data)? canShowForeground;

  static bool get fcmReady => _fcmReady;
  static String? get currentToken => _registration.token;

  static const _channels = <AndroidNotificationChannel>[
    AndroidNotificationChannel(
      'pair_requests',
      'Pair Requests & Matches',
      description: 'Pair requests, accepted pairs, and shared-space updates.',
      importance: Importance.max,
    ),
    AndroidNotificationChannel(
      'reactions',
      'Waves & Hearts',
      description: 'Waves and hearts sent to your profile in Discover.',
      importance: Importance.high,
    ),
    AndroidNotificationChannel(
      'messages',
      'Pair Chat',
      description: 'Private chat messages, photos, and voice notes.',
      importance: Importance.high,
    ),
    AndroidNotificationChannel(
      'calls',
      'Voice & Video Calls',
      description: 'Incoming voice and video calls from your pair.',
      importance: Importance.max,
    ),
    AndroidNotificationChannel(
      'games',
      'Two-Player Games',
      description: 'Game invites from your pair.',
      importance: Importance.high,
    ),
    AndroidNotificationChannel(
      'general',
      'Pairzee Alerts',
      description: 'Verification, invites, and account notifications.',
      importance: Importance.defaultImportance,
    ),
  ];

  static Future<void> init() async {
    await _registration.ready();
  }

  static void _open(Map<String, dynamic> data) {
    final url = data['url'];
    onTapRoute?.call(url is String ? url : '/', data);
  }

  static void _openLocalPayload(String? payload) {
    if (payload == null || payload.isEmpty) return;
    try {
      final parsed = jsonDecode(payload);
      if (parsed is Map<String, dynamic>) _open(parsed);
    } catch (_) {
      // An old or malformed notification cannot navigate the application.
    }
  }

  static Future<void> _initLocal() async {
    const androidInit = AndroidInitializationSettings('ic_pairzee_notification');
    await _local.initialize(
      const InitializationSettings(android: androidInit),
      onDidReceiveNotificationResponse: (resp) => _openLocalPayload(resp.payload),
    );
    final android = _local.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) {
      for (final channel in _channels) {
        await android.createNotificationChannel(channel);
      }
    }
    final launch = await _local.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) {
      _openLocalPayload(launch?.notificationResponse?.payload);
    }
  }

  static AndroidFlutterLocalNotificationsPlugin? get _android =>
      _local.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  static Future<bool?> notificationsEnabled() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      return await _android?.areNotificationsEnabled();
    } catch (_) {
      return null;
    }
  }

  // Android's normal runtime dialog stays over Pairzee. Only call this from a
  // user-selected action, not while initializing push or refreshing a token.
  static Future<bool?> requestNotificationPermission() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    if (_permissionRequest case final inFlight?) return inFlight;
    final request = _requestNotificationPermission();
    _permissionRequest = request;
    try {
      return await request;
    } finally {
      _permissionRequest = null;
    }
  }

  static Future<bool?> _requestNotificationPermission() async {
    try {
      if (await notificationsEnabled() == true) return true;
      return await _android?.requestNotificationsPermission();
    } catch (_) {
      return null;
    }
  }

  static Future<bool> _init() async {
    try {
      await (_localInitialization ??= _initLocal()).catchError((Object error) {
        _localInitialization = null;
        debugPrint('Pairzee push: local notifications could not initialize (${error.runtimeType})');
      });
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(pairzeeFcmBackgroundHandler);

      // FCM's notification payload is rendered by Android when backgrounded.
      // The Dart listener posts a local alert only while in the foreground.
      FirebaseMessaging.onMessage.listen((msg) {
        if (NativeCallBridge.isNativeEvent(msg.data)) {
          unawaited(NativeCallBridge.receive(msg.data));
          return;
        }
        final url = msg.data['url'];
        final intent = PushIntent.parse(url is String ? url : '/', msg.data);
        if (intent == null ||
            intent.expired(DateTime.now()) ||
            canShowForeground?.call(msg.data) != true) {
          return;
        }
        final event = msg.data['eventId'];
        final eventId = event is String && event.isNotEmpty ? event : msg.messageId;
        if (eventId != null) {
          if (!_recentForegroundEvents.add(eventId)) return;
          if (_recentForegroundEvents.length > 128) {
            _recentForegroundEvents.remove(_recentForegroundEvents.first);
          }
        }
        final notification = msg.notification;
        // Data-only messages are not user-visible; don't invent generic alerts.
        if (notification == null) return;
        final channel = msg.data['channelId'];
        unawaited(showLocal(
          title: notification.title ?? 'Pairzee',
          body: notification.body ?? '',
          channelId: channel is String ? channel : 'general',
          payload: msg.data,
          eventId: eventId,
        ));
      });
      FirebaseMessaging.onMessageOpenedApp.listen((msg) => _open(msg.data));
      FirebaseMessaging.instance.onTokenRefresh.listen(
        (token) =>
            unawaited(_registration.refresh(token).catchError((Object error) {
          debugPrint('Pairzee push: token refresh could not be registered');
        })),
        onError: (Object error) {
          debugPrint('Pairzee push: Firebase token stream reported an error');
        },
      );
      _fcmReady = true;
      try {
        final initial = await FirebaseMessaging.instance.getInitialMessage();
        if (initial != null) _open(initial.data);
      } catch (_) {
        // A launch payload lookup failure does not disable transport/token sync.
      }
      return true;
    } catch (e) {
      debugPrint('Pairzee push: initialization failed (${e.runtimeType})');
      return false;
    }
  }

  static Future<void> syncTokenWithApi({
    bool Function()? stillCurrent,
    String? scope,
  }) async {
    try {
      await _registration.sync(stillCurrent: stillCurrent, scope: scope);
    } catch (e) {
      debugPrint('Pairzee push: device registration failed (${e.runtimeType})');
    }
  }

  @visibleForTesting
  static AndroidNotificationDetails androidDetailsFor(String channelId) {
    final channel = _channels.firstWhere(
      (value) => value.id == channelId,
      orElse: () => _channels.last,
    );
    return AndroidNotificationDetails(
      channel.id,
      channel.name,
      channelDescription: channel.description,
      importance: channel.importance,
      priority: Priority.high,
      timeoutAfter: pairzeeActivityRetention.inMilliseconds,
      // The OS respects the user's lock-screen notification settings.
      visibility: channel.id == 'messages' ? NotificationVisibility.private : null,
    );
  }

  static Future<void> showLocal({
    required String title,
    required String body,
    String channelId = 'general',
    Map<String, dynamic> payload = const {},
    String? eventId,
  }) async {
    try {
      final details = androidDetailsFor(channelId);
      await _local.show(
        eventId == null
            ? DateTime.now().microsecondsSinceEpoch.remainder(0x7fffffff)
            : eventId.hashCode & 0x7fffffff,
        title,
        body,
        NotificationDetails(android: details),
        payload: jsonEncode(payload),
      );
    } catch (_) {
      debugPrint('Pairzee push: Android could not show the notification');
    }
  }
}
