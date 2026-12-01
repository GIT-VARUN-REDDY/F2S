import 'dart:async';
import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'api_client.dart';

@pragma('vm:entry-point')
Future<void> pairzeeFcmBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp();
  } catch (_) {
    // Firebase options absent until google-services.json is bundled.
  }
}

class PushService {
  static final FlutterLocalNotificationsPlugin _local = FlutterLocalNotificationsPlugin();
  static bool _initialized = false;
  static bool _fcmReady = false;
  static String? _fcmToken;
  static void Function(String url, Map<String, dynamic> data)? onTapRoute;

  static bool get fcmReady => _fcmReady;
  static String? get currentToken => _fcmToken;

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
    if (_initialized) return;
    _initialized = true;

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    await _local.initialize(
      const InitializationSettings(android: androidInit),
      onDidReceiveNotificationResponse: (resp) {
        if (resp.payload == null || resp.payload!.isEmpty) return;
        try {
          final parsed = jsonDecode(resp.payload!) as Map<String, dynamic>;
          onTapRoute?.call((parsed['url'] as String?) ?? '/', parsed);
        } catch (_) {}
      },
    );

    final androidPlugin = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin != null) {
      await androidPlugin.requestNotificationsPermission();
      for (final ch in _channels) {
        await androidPlugin.createNotificationChannel(ch);
      }
    }

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      _fcmReady = true;
      FirebaseMessaging.onBackgroundMessage(pairzeeFcmBackgroundHandler);
      await FirebaseMessaging.instance.requestPermission(alert: true, badge: true, sound: true);
      await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true);

      FirebaseMessaging.onMessage.listen((msg) {
        final notif = msg.notification;
        final title = notif?.title ?? (msg.data['title'] as String?) ?? 'Pairzee';
        final body = notif?.body ?? (msg.data['body'] as String?) ?? '';
        final ch = (msg.data['channelId'] as String?) ?? 'general';
        if (title.isNotEmpty) {
          unawaited(showLocal(title: title, body: body, channelId: ch, payload: msg.data));
        }
      });

      FirebaseMessaging.onMessageOpenedApp.listen((msg) {
        onTapRoute?.call((msg.data['url'] as String?) ?? '/', msg.data);
      });

      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) {
        onTapRoute?.call((initial.data['url'] as String?) ?? '/', initial.data);
      }

      FirebaseMessaging.instance.onTokenRefresh.listen((token) {
        _fcmToken = token;
        if (ApiClient.hasSession) unawaited(ApiClient.registerFcmToken(token).catchError((_) {}));
      });
    } catch (e) {
      _fcmReady = false;
      debugPrint('FCM not active yet (bundle google-services.json to enable background wakeup): $e');
    }
  }

  static Future<void> syncTokenWithApi() async {
    if (!_fcmReady || !ApiClient.hasSession) return;
    try {
      _fcmToken ??= await FirebaseMessaging.instance.getToken();
      if (_fcmToken != null && _fcmToken!.isNotEmpty) {
        await ApiClient.registerFcmToken(_fcmToken!);
      }
    } catch (_) {
      // Best effort.
    }
  }

  static Future<void> showLocal({
    required String title,
    required String body,
    String channelId = 'general',
    Map<String, dynamic> payload = const {},
  }) async {
    final details = AndroidNotificationDetails(
      channelId,
      channelId,
      importance: channelId == 'calls' || channelId == 'pair_requests' ? Importance.max : Importance.high,
      priority: Priority.high,
    );
    await _local.show(
      DateTime.now().millisecondsSinceEpoch.remainder(100000),
      title,
      body,
      NotificationDetails(android: details),
      payload: jsonEncode(payload),
    );
  }
}

