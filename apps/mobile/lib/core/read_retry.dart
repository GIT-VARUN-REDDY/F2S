import 'package:dio/dio.dart';

/// Retry a narrow set of read-only Android routes once when a gateway fails
/// immediately. Never silently replay mutations, auth refresh, or a full
/// request timeout; their existing handling remains unchanged.
Future<T> retryEarlyGatewayRead<T>(
  String path,
  Future<T> Function() request, {
  required bool Function() stillCurrent,
  Future<void> Function(Duration) pause = Future<void>.delayed,
}) async {
  const eligible = {
    '/auth/me',
    '/pairs/current',
    '/notifications',
    '/discover'
  };
  if (!eligible.contains(path)) return request();

  final started = Stopwatch()..start();
  try {
    return await request();
  } on DioException catch (error) {
    if (!const {502, 503, 504}.contains(error.response?.statusCode) ||
        started.elapsed > const Duration(seconds: 3) ||
        !stillCurrent()) {
      rethrow;
    }
    await pause(const Duration(milliseconds: 550));
    if (!stillCurrent()) rethrow;
    return request();
  }
}
