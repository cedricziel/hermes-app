import 'package:dio/dio.dart' show DioException;

/// The reason a dashboard refusal carries, in the server's own words: the
/// `detail` sentence of a 4xx, the message of its first validation row, or a
/// short plain-text body.
///
/// Null for what a person cannot use: no answer at all, a 5xx (whose `detail`
/// is an unhandled error), an HTML page from a proxy, or an empty body. The
/// caller words those cases itself, since only it knows what was being done.
String? serverRefusalDetail(Object? error, {int limit = 300}) {
  final response = error is DioException ? error.response : null;
  final status = response?.statusCode ?? 0;
  if (status < 400 || status >= 500) return null;
  final detail = switch (response?.data) {
    {'detail': final String detail} => detail,
    {'detail': final List<dynamic> rows} => _firstMessage(rows),
    final String body => body,
    _ => null,
  };
  if (detail == null) return null;
  final line = detail.replaceAll(RegExp(r'\s+'), ' ').trim();
  // A proxy's error page is not a reason anyone reads.
  if (line.isEmpty || line.startsWith('<')) return null;
  return line.length > limit ? '${line.substring(0, limit)}…' : line;
}

String? _firstMessage(List<dynamic> rows) {
  for (final row in rows) {
    if (row is! Map) continue;
    final message = row['msg'];
    if (message is String && message.isNotEmpty) return message;
  }
  return null;
}
