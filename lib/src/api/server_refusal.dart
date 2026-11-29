import 'package:dio/dio.dart' show DioException;

/// The reason a dashboard refusal carries, in the server's own words: the
/// `detail` sentence of a 4xx, or the message of its first validation row.
///
/// A structured reason is returned whole: the caller shows it where it can be
/// read to the end. Only an untyped body — a proxy's page or a stray line — is
/// cut to [limit], since nothing guarantees its length.
///
/// Null for what a person cannot use: no answer at all, a 5xx (whose `detail`
/// is an unhandled error), an HTML page, or an empty body. The caller words
/// those cases itself, since only it knows what was being done.
String? serverRefusalDetail(Object? error, {int limit = 300}) {
  final response = error is DioException ? error.response : null;
  final status = response?.statusCode ?? 0;
  if (status < 400 || status >= 500) return null;
  final (raw, cut) = switch (response?.data) {
    {'detail': final String detail} => (detail, false),
    {'detail': final List<dynamic> rows} => (_firstMessage(rows), false),
    final String body => (body, true),
    _ => (null, false),
  };
  if (raw == null) return null;
  final line = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  // A proxy's error page is not a reason anyone reads.
  if (line.isEmpty || line.startsWith('<')) return null;
  if (!cut || line.length <= limit) return line;
  return '${line.substring(0, limit)}…';
}

String? _firstMessage(List<dynamic> rows) {
  for (final row in rows) {
    if (row is! Map) continue;
    final message = row['msg'];
    if (message is String && message.isNotEmpty) return message;
  }
  return null;
}
