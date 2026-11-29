import 'package:dio/dio.dart';

/// Whether [error] is Hermes' "Session store is not initialized. Start this
/// profile's gateway to initialize it." refusal.
///
/// Since 0.23 a profile whose `state.db` the gateway has never opened answers
/// this 503 on the session and usage routes. It means the profile holds no
/// chats and no usage yet, not that the server is broken, so a caller that can
/// show that empty state should. The detail text is the only signal the server
/// gives; another 503 is a real failure.
bool isUninitializedStore(DioException error) {
  if (error.response?.statusCode != 503) return false;
  final body = error.response?.data;
  final detail = body is Map ? body['detail'] : null;
  return detail is String &&
      detail.startsWith('Session store is not initialized');
}
