import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'config.dart';
import 'growth.dart';
import 'models.dart';
import 'read_retry.dart';

class ApiError implements Exception {
  ApiError(this.message, {this.code, this.statusCode});
  final String message;
  final String? code;
  final int? statusCode;
  @override
  String toString() => message;
}

class CancelTokenSource {
  final _token = CancelToken();
  void cancel() => _token.cancel();
}

class ApiClient {
  static const _kAccess = 'pairzee.access_token';
  static const _kRefresh = 'pairzee.refresh_token';

  static final FlutterSecureStorage _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static String? _accessToken;
  static String? _refreshToken;
  static Future<bool>? _refreshInFlight;

  static final Dio _dio = _buildDio();

  static Dio _buildDio() {
    final d = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 30),
        headers: const {'X-Client-Platform': 'mobile'},
      ),
    );
    d.interceptors.add(
      InterceptorsWrapper(
        onRequest: (opts, handler) {
          opts.baseUrl = '${AppConfig.apiUrl}/api';
          if (_accessToken != null && _accessToken!.isNotEmpty) {
            opts.headers['Authorization'] = 'Bearer $_accessToken';
          }
          handler.next(opts);
        },
        onError: (err, handler) async {
          final status = err.response?.statusCode;
          final path = err.requestOptions.path;
          final alreadyRetried = err.requestOptions.extra['_retried'] == true;
          if (status == 401 &&
              !alreadyRetried &&
              !path.contains('/auth/refresh') &&
              !path.contains('/auth/login') &&
              !path.contains('/auth/register') &&
              !path.startsWith('/auth/email/')) {
            bool ok;
            try {
              ok = await refreshTokens();
            } on DioException catch (refreshError) {
              // An offline refresh is not proof that the session expired.
              handler.next(refreshError);
              return;
            } catch (_) {
              handler.next(err);
              return;
            }
            if (ok) {
              final req = err.requestOptions;
              req.extra['_retried'] = true;
              req.headers['Authorization'] = 'Bearer $_accessToken';
              try {
                final res = await d.fetch(req);
                handler.resolve(res);
                return;
              } catch (e) {
                if (e is DioException) {
                  handler.next(e);
                  return;
                }
              }
            }
          }
          handler.next(err);
        },
      ),
    );
    return d;
  }

  static Future<void> loadTokens() async {
    try {
      final tokens = await Future.wait([
        _storage.read(key: _kAccess),
        _storage.read(key: _kRefresh),
      ]).timeout(const Duration(milliseconds: 1500));
      _accessToken = tokens[0];
      _refreshToken = tokens[1];
    } catch (_) {
      _accessToken = null;
      _refreshToken = null;
      // A slow or unavailable Keystore must not erase saved credentials.
      rethrow;
    }
  }

  static bool get hasSession =>
      (_accessToken?.isNotEmpty ?? false) || (_refreshToken?.isNotEmpty ?? false);

  static Future<void> saveTokens(Map<String, dynamic>? tokens) async {
    if (tokens == null) return;
    final at = tokens['accessToken'] as String?;
    final rt = tokens['refreshToken'] as String?;
    if (at != null && at.isNotEmpty) {
      _accessToken = at;
      await _storage.write(key: _kAccess, value: at);
    }
    if (rt != null && rt.isNotEmpty) {
      _refreshToken = rt;
      await _storage.write(key: _kRefresh, value: rt);
    }
  }

  static Future<void> clearTokens() async {
    _accessToken = null;
    _refreshToken = null;
    await _storage.delete(key: _kAccess);
    await _storage.delete(key: _kRefresh);
  }

  static Future<bool> refreshTokens() {
    _refreshInFlight ??= _doRefresh().whenComplete(() => _refreshInFlight = null);
    return _refreshInFlight!;
  }

  static Future<bool> _doRefresh() async {
    if (_refreshToken == null || _refreshToken!.isEmpty) return false;
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/auth/refresh',
        data: {'refreshToken': _refreshToken},
        options: Options(headers: {'X-Refresh-Token': _refreshToken!}),
      );
      final tokens = res.data?['tokens'] as Map<String, dynamic>?;
      await saveTokens(tokens);
      return tokens != null;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 401 || status == 403) return false;
      rethrow;
    }
  }

  static Never _rethrow(Object e) {
    if (e is DioException) {
      final data = e.response?.data;
      if (data is Map<String, dynamic>) {
        final err = data['error'];
        if (err is Map<String, dynamic>) {
          throw ApiError(
            (err['message'] as String?) ?? 'Request failed',
            code: err['code'] as String?,
            statusCode: e.response?.statusCode,
          );
        }
        if (data['message'] is String) {
          throw ApiError(data['message'] as String, statusCode: e.response?.statusCode);
        }
      }
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.sendTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.connectionError) {
        throw ApiError('Could not reach Pairzee servers. Check your connection.');
      }
      final status = e.response?.statusCode;
      throw ApiError(
        status != null && status >= 500
            ? 'Pairzee is temporarily unavailable. Please try again.'
            : 'Could not complete the request. Please try again.',
        statusCode: status,
      );
    }
    throw ApiError('Something went wrong. Please try again.');
  }

  static Future<Map<String, dynamic>> _get(String path, {Map<String, dynamic>? query}) async {
    try {
      final host = AppConfig.apiUrl;
      final refreshToken = _refreshToken;
      final res = await retryEarlyGatewayRead(
        path,
        () => _dio.get<Map<String, dynamic>>(path, queryParameters: query),
        stillCurrent: () => AppConfig.apiUrl == host && _refreshToken == refreshToken,
      );
      return res.data ?? {};
    } catch (e) {
      _rethrow(e);
    }
  }

  static Future<Map<String, dynamic>> _post(String path, [Object? data]) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(path, data: data);
      return res.data ?? {};
    } catch (e) {
      _rethrow(e);
    }
  }

  static Future<Map<String, dynamic>> _put(String path, [Object? data]) async {
    try {
      final res = await _dio.put<Map<String, dynamic>>(path, data: data);
      return res.data ?? {};
    } catch (e) {
      _rethrow(e);
    }
  }

  static Future<Map<String, dynamic>> _patch(String path, [Object? data]) async {
    try {
      final res = await _dio.patch<Map<String, dynamic>>(path, data: data);
      return res.data ?? {};
    } catch (e) {
      _rethrow(e);
    }
  }

  static Future<Map<String, dynamic>> _delete(String path, [Object? data]) async {
    try {
      final res = await _dio.delete<Map<String, dynamic>>(path, data: data);
      return res.data ?? {};
    } catch (e) {
      _rethrow(e);
    }
  }

  // ---- Auth ----
  static Future<UserMe?> me() async {
    final res = await _get('/auth/me');
    final u = res['user'] as Map<String, dynamic>?;
    return u == null ? null : UserMe.fromJson(u);
  }

  static Future<Map<String, dynamic>> login(String email, String password) async {
    final res = await _post('/auth/login', {'email': email.trim(), 'password': password});
    await saveTokens(res['tokens'] as Map<String, dynamic>?);
    return res;
  }

  static Future<Map<String, dynamic>> register(String name, String email, String password, {String? ref}) async {
    final res = await _post('/auth/register', {
      'name': name.trim(),
      'email': email.trim(),
      'password': password,
      if (ref != null && ref.trim().isNotEmpty) 'ref': ref.trim(),
    });
    await saveTokens(res['tokens'] as Map<String, dynamic>?);
    return res;
  }

  static Future<int> startEmailSignIn(String email) async {
    final body = await _post('/auth/email/start', {'email': email.trim()});
    return ((body['resendAfterSeconds'] as num?)?.toInt() ?? 60)
        .clamp(1, 120)
        .toInt();
  }

  static Future<void> verifyEmailSignIn(String email, String code, String ref) async {
    final body = await _post('/auth/email/verify', {
      'email': email.trim(),
      'code': code.trim(),
      if (ref.trim().isNotEmpty) 'ref': ref.trim(),
    });
    final tokens = body['tokens'] as Map<String, dynamic>?;
    if (tokens?['accessToken'] is! String ||
        tokens?['refreshToken'] is! String) {
      throw ApiError('Could not start a session. Try signing in again.');
    }
    await saveTokens(tokens);
  }

  static Future<UserMe> verifyEmailCode(String email, String code) async {
    final res = await _post('/auth/verify-email', {'email': email.trim(), 'code': code.trim()});
    await saveTokens(res['tokens'] as Map<String, dynamic>?);
    return UserMe.fromJson(res['user'] as Map<String, dynamic>);
  }

  static Future<String> resendVerification(String email) async {
    final res = await _post('/auth/resend-verification', {'email': email.trim()});
    return (res['message'] as String?) ?? 'Verification code sent.';
  }

  static Future<String> forgotPassword(String email) async {
    final res = await _post('/auth/forgot-password', {'email': email.trim()});
    return (res['message'] as String?) ?? 'Reset instructions sent if account exists.';
  }

  static Future<String> resetPassword(String token, String password) async {
    final res = await _post('/auth/reset-password', {'token': token.trim(), 'password': password});
    return (res['message'] as String?) ?? 'Password updated. You can sign in now.';
  }

  static Future<String?> googleClientId() async {
    final res = await _get('/auth/google/config');
    return res['clientId'] as String?;
  }

  static Future<UserMe> googleSignIn(String idToken, {String? ref}) async {
    final res = await _post('/auth/google', {
      'credential': idToken,
      if (ref != null && ref.trim().isNotEmpty) 'ref': ref.trim(),
    });
    await saveTokens(res['tokens'] as Map<String, dynamic>?);
    return UserMe.fromJson(res['user'] as Map<String, dynamic>);
  }

  static Future<String> socketToken() async {
    final res = await _get('/auth/socket-token');
    return (res['token'] as String?) ?? '';
  }

  static Future<void> logout({String? fcmToken}) async {
    if (fcmToken != null && fcmToken.isNotEmpty) {
      await _post('/push/fcm/unregister', {'token': fcmToken}).catchError((_) => <String, dynamic>{});
    }
    await _post('/auth/logout', {if (_refreshToken != null) 'refreshToken': _refreshToken}).catchError((_) => <String, dynamic>{});
    await clearTokens();
  }

  static Future<void> deleteAccount(String? password) async {
    await _post('/auth/delete-account', {
      if (password != null && password.isNotEmpty) 'password': password,
      'confirm': 'DELETE',
    });
    await clearTokens();
  }

  // ---- Profile & Uploads ----
  static Future<String> prepareLiveSelfie(
    CancelTokenSource cancellation,
  ) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/profile/live-selfie/prepare',
        data: {'consent': 'live-selfie-v1'},
        cancelToken: cancellation._token,
      );
      final reference = res.data?['reference'];
      if (reference is! String || !RegExp(r'^[\w-]{24}$').hasMatch(reference)) {
        throw ApiError('The profile-photo check did not finish. Try again.');
      }
      return reference;
    } catch (e) {
      if (e is ApiError) rethrow;
      _rethrow(e);
    }
  }

  static Future<({String id, int direction})> startLiveSelfie(
    String frontDigest, CancelTokenSource cancellation, {String? reference}
  ) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>('/profile/live-selfie/challenge',
        data: {
          'consent': 'live-selfie-v1', 'frontDigest': frontDigest,
          if (reference != null) 'reference': reference,
        },
        cancelToken: cancellation._token);
      final json = res.data!;
      return (id: json['challenge'] as String, direction: json['direction'] as int);
    } catch (e) {
      _rethrow(e);
    }
  }

  static Future<UserMe> submitLiveSelfie(String challenge, Uint8List front,
      Uint8List turning, CancelTokenSource cancellation) async {
    final packet = Uint8List(4 + front.length + turning.length);
    ByteData.sublistView(packet).setUint32(0, front.length);
    packet.setRange(4, 4 + front.length, front);
    packet.setRange(4 + front.length, packet.length, turning);
    try {
      final response = await _dio.post<Map<String, dynamic>>('/profile/live-selfie/submit',
        data: packet, cancelToken: cancellation._token,
        options: Options(contentType: 'application/octet-stream', headers: {
          'Content-Length': packet.length, 'X-Selfie-Challenge': challenge,
        }));
      return UserMe.fromJson(response.data!['user'] as Map<String, dynamic>);
    } catch (e) {
      _rethrow(e);
    } finally {
      packet.fillRange(0, packet.length, 0);
    }
  }

  static Future<UserMe> saveProfile(Map<String, dynamic> patch) async {
    final res = await _put('/profile', patch);
    return UserMe.fromJson(res['user'] as Map<String, dynamic>);
  }

  static Future<UserMe> repairMainProfilePhoto(String publicId) async {
    final res = await _patch('/profile/main-photo', {'publicId': publicId});
    return UserMe.fromJson(res['user'] as Map<String, dynamic>);
  }

  static Future<UserMe> setMood(String? mood) async {
    final res = await _patch('/profile/mood', {'mood': mood});
    return UserMe.fromJson(res['user'] as Map<String, dynamic>);
  }

  static Future<UserMe> setSettings({required bool dnd}) async {
    final res = await _patch('/profile/settings', {'dnd': dnd});
    return UserMe.fromJson(res['user'] as Map<String, dynamic>);
  }

  static Future<void> submitVerification(String publicId) async {
    await _post('/profile/verification', {'publicId': publicId});
  }

  static Future<GrowthStatus> growthStatus() async {
    try {
      return GrowthStatus.fromJson(await _get('/growth'));
    } on ApiError catch (error) {
      if (error.statusCode == 404) return const GrowthStatus(enabled: false);
      rethrow;
    }
  }

  static Future<GrowthStatus> submitGrowthAnswer(
    String id, int choice, int guess,
  ) async => GrowthStatus.fromJson(
    await _post('/growth/answer', {'id': id, 'choice': choice, 'guess': guess}),
  );

  static Future<String> createGrowthInvite() async {
    final result = await _post('/growth/invites');
    final raw = result['code'];
    final code = raw is String ? parseGrowthInvite(raw) : null;
    if (code == null || raw != code) {
      throw ApiError('Could not create an invite. Please try again.');
    }
    return code;
  }

  static Future<void> redeemGrowthInvite(String code) async {
    final result = await _post('/growth/invites/redeem', {'code': code});
    if (result['ok'] != true) {
      throw ApiError('Could not send this pair request. Please try again.');
    }
  }

  static Future<({String code, String url, int joined})> inviteInfo() async {
    final res = await _get('/profile/invite');
    return (
      code: (res['code'] as String?) ?? '',
      url: (res['url'] as String?) ?? '',
      joined: (res['joined'] as num?)?.toInt() ?? 0,
    );
  }

  static Future<void> recordActivity(String page) async {
    await _post('/profile/activity', {'page': page});
  }

  static Future<PhotoDto> uploadMedia(File file, String kind, {void Function(double progress)? onProgress}) async {
    final sign = await _post('/uploads/sign', {'kind': kind});
    final uploadUrl = sign['uploadUrl'] as String;
    final fields = (sign['fields'] as Map<String, dynamic>).map((k, v) => MapEntry(k, '$v'));

    final form = FormData.fromMap({
      ...fields,
      'file': await MultipartFile.fromFile(file.path),
    });
    final plain = Dio();
    final res = await plain.post<Map<String, dynamic>>(
      uploadUrl,
      data: form,
      onSendProgress: (sent, total) {
        if (total > 0 && onProgress != null) onProgress(sent / total);
      },
    );
    final data = res.data ?? {};
    final secureUrl = (data['secure_url'] as String?) ?? '';
    return PhotoDto(
      publicId: (data['public_id'] as String?) ?? '',
      url: secureUrl,
      thumb: secureUrl,
      width: (data['width'] as num?)?.toInt() ?? 800,
      height: (data['height'] as num?)?.toInt() ?? 800,
    );
  }

  // ---- Discover ----
  static Future<({List<ProfileDto> items, String? nextCursor})> discover({
    int minAge = 18,
    int maxAge = 80,
    int? maxKm,
    bool verifiedOnly = false,
    bool onlineOnly = false,
    List<String> genders = const [],
    List<String> interests = const [],
    String? cursor,
  }) async {
    final res = await _get('/discover', query: {
      'minAge': minAge,
      'maxAge': maxAge,
      if (maxKm != null) 'maxKm': maxKm,
      if (verifiedOnly) 'verified': 'true',
      if (onlineOnly) 'online': 'true',
      if (genders.isNotEmpty) 'gender': genders.join(','),
      if (interests.isNotEmpty) 'interests': interests.join(','),
      if (cursor != null) 'cursor': cursor,
    });
    final list = (res['items'] as List?)?.whereType<Map<String, dynamic>>().map(ProfileDto.fromJson).toList() ?? const [];
    return (items: list, nextCursor: res['nextCursor'] as String?);
  }

  static final _mutualLikeHints = StreamController<void>.broadcast();
  static Stream<void> get mutualLikeHints => _mutualLikeHints.stream;
  static void signalMutualLikeRefresh() => _mutualLikeHints.add(null);

  static Future<List<({String id, String name})>> mutualLikeSuggestions() async {
    final res = await _get('/discover/mutual-likes');
    final items = (res['items'] as List?)?.whereType<Map<String, dynamic>>() ?? const [];
    return [
      for (final item in items)
        if (item['id'] is String && item['name'] is String)
          (id: item['id'] as String, name: item['name'] as String),
    ];
  }

  static Future<ProfileDto?> dailyPick() async {
    final res = await _get('/discover/daily');
    final p = res['profile'] as Map<String, dynamic>?;
    return p == null ? null : ProfileDto.fromJson(p);
  }

  static Future<void> swipe(String userId, String action) async {
    await _post('/discover/swipe', {'userId': userId, 'action': action});
    if (action == 'heart') signalMutualLikeRefresh();
  }

  static Future<ProfileDto?> undoSkip() async {
    final res = await _post('/discover/undo');
    final p = res['profile'] as Map<String, dynamic>?;
    return p == null ? null : ProfileDto.fromJson(p);
  }

  // ---- Pairs & Notifications ----
  static Future<PairDto?> currentPair(String meId) async {
    final res = await _get('/pairs/current');
    final p = res['pair'] as Map<String, dynamic>?;
    return p == null ? null : PairDto.fromJson(p, meId);
  }

  static Future<List<Map<String, dynamic>>> pairRequests() async {
    final res = await _get('/pairs/requests');
    return (res['items'] as List?)?.whereType<Map<String, dynamic>>().toList() ?? const [];
  }

  static Future<Map<String, dynamic>> sendPairRequest(String to, {String? message, bool mutualLikeOnly = false}) {
    return _post(mutualLikeOnly ? '/pairs/requests/mutual-like' : '/pairs/requests', {
      'to': to,
      if (message != null && message.trim().isNotEmpty) 'message': message.trim(),
    });
  }

  static Future<PairDto> acceptPairRequest(String id, String meId) async {
    final res = await _post('/pairs/requests/$id/accept');
    return PairDto.fromJson(res['pair'] as Map<String, dynamic>, meId);
  }

  static Future<void> declinePairRequest(String id) async {
    await _post('/pairs/requests/$id/decline');
  }

  static Future<void> cancelPairRequest(String id) async {
    await _delete('/pairs/requests/$id');
  }

  static Future<void> unpair() async {
    await _delete('/pairs/current');
  }

  static Future<void> clearNotifications() async {
    await _delete('/notifications/all');
  }

  static Future<({List<NotificationDto> items, int unread})> notifications() async {
    final res = await _get('/notifications');
    final items = (res['items'] as List?)?.whereType<Map<String, dynamic>>().map(NotificationDto.fromJson).toList() ?? const [];
    return (items: items, unread: (res['unread'] as num?)?.toInt() ?? 0);
  }

  static Future<void> markNotificationsRead([List<String>? ids]) async {
    await _post('/notifications/read', ids == null ? <String, dynamic>{} : {'ids': ids});
  }

  // ---- Chat, Safety, Calls, Browser, Push ----
  static Future<({List<ChatMessageDto> items, String? nextCursor, bool deliveryPreview})> chatMessages({String? before}) async {
    final res = await _get('/chat/messages', query: {if (before != null) 'before': before});
    final items = (res['items'] as List?)?.whereType<Map<String, dynamic>>().map(ChatMessageDto.fromJson).toList() ?? const [];
    return (items: items, nextCursor: res['nextCursor'] as String?, deliveryPreview: res['deliveryPreview'] == true);
  }

  static Future<ChatMessageDto?> sendChatMessageRest(Map<String, dynamic> payload) async {
    final res = await _post('/chat/messages', payload);
    final raw = res['message'];
    return raw is Map<String, dynamic> ? ChatMessageDto.fromJson(raw) : null;
  }

  static Future<void> markChatReadRest() async {
    await _post('/chat/read');
  }

  static Future<void> reportUser(String userId, String reason, {String? details}) async {
    await _post('/safety/report', {
      'userId': userId,
      'reason': reason,
      if (details != null && details.trim().isNotEmpty) 'details': details.trim(),
    });
  }

  static Future<void> blockUser(String userId) async {
    await _post('/safety/block', {'userId': userId});
  }

  static Future<void> unblockUser(String userId) async {
    await _delete('/safety/block/$userId');
  }

  static Future<List<({String id, String name, String? photo})>> blockedUsers() async {
    final res = await _get('/safety/blocks');
    final items = (res['items'] as List?)?.whereType<Map<String, dynamic>>() ?? const [];
    return items
        .map((m) {
          final photos = (m['photos'] as List?)?.whereType<Map<String, dynamic>>().toList();
          final thumb = photos?.firstOrNull?['thumb'] as String? ?? photos?.firstOrNull?['url'] as String?;
          return (
            id: (m['id'] as String?) ?? '',
            name: (m['name'] as String?) ?? 'User',
            photo: thumb,
          );
        })
        .where((e) => e.id.isNotEmpty)
        .toList();
  }

  static Future<List<Map<String, dynamic>>> iceServers() async {
    final res = await _get('/calls/ice');
    return (res['iceServers'] as List?)?.whereType<Map<String, dynamic>>().toList() ?? const [];
  }

  static Future<({String url, String token})> browserSession() async {
    final res = await _post('/browser/session');
    return (url: (res['url'] as String?) ?? '', token: (res['token'] as String?) ?? '');
  }

  static Future<void> registerFcmToken(
    String token, {
    bool nativeCallUi = false,
    bool privateChatPreview = false,
  }) async {
    await _post('/push/fcm', {
      'token': token,
      'platform': 'android',
      if (nativeCallUi) 'nativeCallUi': 2,
      if (privateChatPreview) 'privateChatPreview': 1,
    });
  }

  static Future<void> unregisterFcmToken(String token) async {
    await _post('/push/fcm/unregister', {'token': token});
  }

  // ---- Admin / Moderation ----
  static Future<Map<String, dynamic>> adminAnalytics() async {
    return _get('/admin/analytics');
  }

  static Future<List<Map<String, dynamic>>> adminVerifications() async {
    final res = await _get('/admin/verifications');
    return (res['items'] as List?)?.whereType<Map<String, dynamic>>().toList() ?? const [];
  }

  static Future<void> adminReviewVerification(String userId, bool approve) async {
    await _post('/admin/verifications/$userId', {'approve': approve});
  }

  static Future<List<Map<String, dynamic>>> adminReports() async {
    final res = await _get('/admin/reports');
    return (res['items'] as List?)?.whereType<Map<String, dynamic>>().toList() ?? const [];
  }

  static Future<void> adminReviewReport(String id, bool hideTarget) async {
    await _post('/admin/reports/$id/review', {'hideTarget': hideTarget});
  }
}

).hasMatch(reference)) {
        throw ApiError('The profile-photo check did not finish. Try again.');
      }
      return reference;
    } catch (e) {
      if (e is ApiError) rethrow;
      _rethrow(e);
    }
  }

  static Future<({String id, int direction})> startLiveSelfie(
    String frontDigest, CancelTokenSource cancellation,
  ) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>('/profile/live-selfie/challenge',
        data: {'consent': 'live-selfie-v1', 'frontDigest': frontDigest},
        cancelToken: cancellation._token);
      final json = res.data!;
      return (id: json['challenge'] as String, direction: json['direction'] as int);
    } catch (e) {
      _rethrow(e);
    }
  }

  static Future<UserMe> submitLiveSelfie(String challenge, Uint8List front,
      Uint8List turning, CancelTokenSource cancellation) async {
    final packet = Uint8List(4 + front.length + turning.length);
    ByteData.sublistView(packet).setUint32(0, front.length);
    packet.setRange(4, 4 + front.length, front);
    packet.setRange(4 + front.length, packet.length, turning);
    try {
      final response = await _dio.post<Map<String, dynamic>>('/profile/live-selfie/submit',
        data: packet, cancelToken: cancellation._token,
        options: Options(contentType: 'application/octet-stream', headers: {
          'Content-Length': packet.length, 'X-Selfie-Challenge': challenge,
        }));
      return UserMe.fromJson(response.data!['user'] as Map<String, dynamic>);
    } catch (e) {
      _rethrow(e);
    } finally {
      packet.fillRange(0, packet.length, 0);
    }
  }

  static Future<UserMe> saveProfile(Map<String, dynamic> patch) async {
    final res = await _put('/profile', patch);
    return UserMe.fromJson(res['user'] as Map<String, dynamic>);
  }

  static Future<UserMe> repairMainProfilePhoto(String publicId) async {
    final res = await _patch('/profile/main-photo', {'publicId': publicId});
    return UserMe.fromJson(res['user'] as Map<String, dynamic>);
  }

  static Future<UserMe> setMood(String? mood) async {
    final res = await _patch('/profile/mood', {'mood': mood});
    return UserMe.fromJson(res['user'] as Map<String, dynamic>);
  }

  static Future<UserMe> setSettings({required bool dnd}) async {
    final res = await _patch('/profile/settings', {'dnd': dnd});
    return UserMe.fromJson(res['user'] as Map<String, dynamic>);
  }

  static Future<void> submitVerification(String publicId) async {
    await _post('/profile/verification', {'publicId': publicId});
  }

  static Future<GrowthStatus> growthStatus() async {
    try {
      return GrowthStatus.fromJson(await _get('/growth'));
    } on ApiError catch (error) {
      if (error.statusCode == 404) return const GrowthStatus(enabled: false);
      rethrow;
    }
  }

  static Future<GrowthStatus> submitGrowthAnswer(
    String id, int choice, int guess,
  ) async => GrowthStatus.fromJson(
    await _post('/growth/answer', {'id': id, 'choice': choice, 'guess': guess}),
  );

  static Future<String> createGrowthInvite() async {
    final result = await _post('/growth/invites');
    final raw = result['code'];
    final code = raw is String ? parseGrowthInvite(raw) : null;
    if (code == null || raw != code) {
      throw ApiError('Could not create an invite. Please try again.');
    }
    return code;
  }

  static Future<void> redeemGrowthInvite(String code) async {
    final result = await _post('/growth/invites/redeem', {'code': code});
    if (result['ok'] != true) {
      throw ApiError('Could not send this pair request. Please try again.');
    }
  }

  static Future<({String code, String url, int joined})> inviteInfo() async {
    final res = await _get('/profile/invite');
    return (
      code: (res['code'] as String?) ?? '',
      url: (res['url'] as String?) ?? '',
      joined: (res['joined'] as num?)?.toInt() ?? 0,
    );
  }

  static Future<void> recordActivity(String page) async {
    await _post('/profile/activity', {'page': page});
  }

  static Future<PhotoDto> uploadMedia(File file, String kind, {void Function(double progress)? onProgress}) async {
    final sign = await _post('/uploads/sign', {'kind': kind});
    final uploadUrl = sign['uploadUrl'] as String;
    final fields = (sign['fields'] as Map<String, dynamic>).map((k, v) => MapEntry(k, '$v'));

    final form = FormData.fromMap({
      ...fields,
      'file': await MultipartFile.fromFile(file.path),
    });
    final plain = Dio();
    final res = await plain.post<Map<String, dynamic>>(
      uploadUrl,
      data: form,
      onSendProgress: (sent, total) {
        if (total > 0 && onProgress != null) onProgress(sent / total);
      },
    );
    final data = res.data ?? {};
    final secureUrl = (data['secure_url'] as String?) ?? '';
    return PhotoDto(
      publicId: (data['public_id'] as String?) ?? '',
      url: secureUrl,
      thumb: secureUrl,
      width: (data['width'] as num?)?.toInt() ?? 800,
      height: (data['height'] as num?)?.toInt() ?? 800,
    );
  }

  // ---- Discover ----
  static Future<({List<ProfileDto> items, String? nextCursor})> discover({
    int minAge = 18,
    int maxAge = 80,
    int? maxKm,
    bool verifiedOnly = false,
    bool onlineOnly = false,
    List<String> genders = const [],
    List<String> interests = const [],
    String? cursor,
  }) async {
    final res = await _get('/discover', query: {
      'minAge': minAge,
      'maxAge': maxAge,
      if (maxKm != null) 'maxKm': maxKm,
      if (verifiedOnly) 'verified': 'true',
      if (onlineOnly) 'online': 'true',
      if (genders.isNotEmpty) 'gender': genders.join(','),
      if (interests.isNotEmpty) 'interests': interests.join(','),
      if (cursor != null) 'cursor': cursor,
    });
    final list = (res['items'] as List?)?.whereType<Map<String, dynamic>>().map(ProfileDto.fromJson).toList() ?? const [];
    return (items: list, nextCursor: res['nextCursor'] as String?);
  }

  static final _mutualLikeHints = StreamController<void>.broadcast();
  static Stream<void> get mutualLikeHints => _mutualLikeHints.stream;
  static void signalMutualLikeRefresh() => _mutualLikeHints.add(null);

  static Future<List<({String id, String name})>> mutualLikeSuggestions() async {
    final res = await _get('/discover/mutual-likes');
    final items = (res['items'] as List?)?.whereType<Map<String, dynamic>>() ?? const [];
    return [
      for (final item in items)
        if (item['id'] is String && item['name'] is String)
          (id: item['id'] as String, name: item['name'] as String),
    ];
  }

  static Future<ProfileDto?> dailyPick() async {
    final res = await _get('/discover/daily');
    final p = res['profile'] as Map<String, dynamic>?;
    return p == null ? null : ProfileDto.fromJson(p);
  }

  static Future<void> swipe(String userId, String action) async {
    await _post('/discover/swipe', {'userId': userId, 'action': action});
    if (action == 'heart') signalMutualLikeRefresh();
  }

  static Future<ProfileDto?> undoSkip() async {
    final res = await _post('/discover/undo');
    final p = res['profile'] as Map<String, dynamic>?;
    return p == null ? null : ProfileDto.fromJson(p);
  }

  // ---- Pairs & Notifications ----
  static Future<PairDto?> currentPair(String meId) async {
    final res = await _get('/pairs/current');
    final p = res['pair'] as Map<String, dynamic>?;
    return p == null ? null : PairDto.fromJson(p, meId);
  }

  static Future<List<Map<String, dynamic>>> pairRequests() async {
    final res = await _get('/pairs/requests');
    return (res['items'] as List?)?.whereType<Map<String, dynamic>>().toList() ?? const [];
  }

  static Future<Map<String, dynamic>> sendPairRequest(String to, {String? message, bool mutualLikeOnly = false}) {
    return _post(mutualLikeOnly ? '/pairs/requests/mutual-like' : '/pairs/requests', {
      'to': to,
      if (message != null && message.trim().isNotEmpty) 'message': message.trim(),
    });
  }

  static Future<PairDto> acceptPairRequest(String id, String meId) async {
    final res = await _post('/pairs/requests/$id/accept');
    return PairDto.fromJson(res['pair'] as Map<String, dynamic>, meId);
  }

  static Future<void> declinePairRequest(String id) async {
    await _post('/pairs/requests/$id/decline');
  }

  static Future<void> cancelPairRequest(String id) async {
    await _delete('/pairs/requests/$id');
  }

  static Future<void> unpair() async {
    await _delete('/pairs/current');
  }

  static Future<void> clearNotifications() async {
    await _delete('/notifications/all');
  }

  static Future<({List<NotificationDto> items, int unread})> notifications() async {
    final res = await _get('/notifications');
    final items = (res['items'] as List?)?.whereType<Map<String, dynamic>>().map(NotificationDto.fromJson).toList() ?? const [];
    return (items: items, unread: (res['unread'] as num?)?.toInt() ?? 0);
  }

  static Future<void> markNotificationsRead([List<String>? ids]) async {
    await _post('/notifications/read', ids == null ? <String, dynamic>{} : {'ids': ids});
  }

  // ---- Chat, Safety, Calls, Browser, Push ----
  static Future<({List<ChatMessageDto> items, String? nextCursor, bool deliveryPreview})> chatMessages({String? before}) async {
    final res = await _get('/chat/messages', query: {if (before != null) 'before': before});
    final items = (res['items'] as List?)?.whereType<Map<String, dynamic>>().map(ChatMessageDto.fromJson).toList() ?? const [];
    return (items: items, nextCursor: res['nextCursor'] as String?, deliveryPreview: res['deliveryPreview'] == true);
  }

  static Future<ChatMessageDto?> sendChatMessageRest(Map<String, dynamic> payload) async {
    final res = await _post('/chat/messages', payload);
    final raw = res['message'];
    return raw is Map<String, dynamic> ? ChatMessageDto.fromJson(raw) : null;
  }

  static Future<void> markChatReadRest() async {
    await _post('/chat/read');
  }

  static Future<void> reportUser(String userId, String reason, {String? details}) async {
    await _post('/safety/report', {
      'userId': userId,
      'reason': reason,
      if (details != null && details.trim().isNotEmpty) 'details': details.trim(),
    });
  }

  static Future<void> blockUser(String userId) async {
    await _post('/safety/block', {'userId': userId});
  }

  static Future<void> unblockUser(String userId) async {
    await _delete('/safety/block/$userId');
  }

  static Future<List<({String id, String name, String? photo})>> blockedUsers() async {
    final res = await _get('/safety/blocks');
    final items = (res['items'] as List?)?.whereType<Map<String, dynamic>>() ?? const [];
    return items
        .map((m) {
          final photos = (m['photos'] as List?)?.whereType<Map<String, dynamic>>().toList();
          final thumb = photos?.firstOrNull?['thumb'] as String? ?? photos?.firstOrNull?['url'] as String?;
          return (
            id: (m['id'] as String?) ?? '',
            name: (m['name'] as String?) ?? 'User',
            photo: thumb,
          );
        })
        .where((e) => e.id.isNotEmpty)
        .toList();
  }

  static Future<List<Map<String, dynamic>>> iceServers() async {
    final res = await _get('/calls/ice');
    return (res['iceServers'] as List?)?.whereType<Map<String, dynamic>>().toList() ?? const [];
  }

  static Future<({String url, String token})> browserSession() async {
    final res = await _post('/browser/session');
    return (url: (res['url'] as String?) ?? '', token: (res['token'] as String?) ?? '');
  }

  static Future<void> registerFcmToken(
    String token, {
    bool nativeCallUi = false,
    bool privateChatPreview = false,
  }) async {
    await _post('/push/fcm', {
      'token': token,
      'platform': 'android',
      if (nativeCallUi) 'nativeCallUi': 2,
      if (privateChatPreview) 'privateChatPreview': 1,
    });
  }

  static Future<void> unregisterFcmToken(String token) async {
    await _post('/push/fcm/unregister', {'token': token});
  }

  // ---- Admin / Moderation ----
  static Future<Map<String, dynamic>> adminAnalytics() async {
    return _get('/admin/analytics');
  }

  static Future<List<Map<String, dynamic>>> adminVerifications() async {
    final res = await _get('/admin/verifications');
    return (res['items'] as List?)?.whereType<Map<String, dynamic>>().toList() ?? const [];
  }

  static Future<void> adminReviewVerification(String userId, bool approve) async {
    await _post('/admin/verifications/$userId', {'approve': approve});
  }

  static Future<List<Map<String, dynamic>>> adminReports() async {
    final res = await _get('/admin/reports');
    return (res['items'] as List?)?.whereType<Map<String, dynamic>>().toList() ?? const [];
  }

  static Future<void> adminReviewReport(String id, bool hideTarget) async {
    await _post('/admin/reports/$id/review', {'hideTarget': hideTarget});
  }
}

