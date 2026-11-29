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
  final (raw, structured) = switch (response?.data) {
    {'detail': final String detail} => (detail, true),
    {'detail': final List<dynamic> rows} => (_firstMessage(rows), true),
    final String body => (body, false),
    _ => (null, false),
  };
  if (raw == null) return null;
  // The dashboard's own sentence names a path or a profile: its spacing is
  // part of what it says, so nothing is collapsed or cut.
  if (structured) return raw.trim().isEmpty ? null : raw;
  final line = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  // A proxy's error page is not a reason anyone reads.
  if (line.isEmpty || line.startsWith('<')) return null;
  if (line.length <= limit) return line;
  // Never cut a surrogate pair: half of an emoji is not a string Flutter can
  // paint, and the whole line would be replaced by a placeholder.
  var end = limit;
  if (end > 0 &&
      end < line.length &&
      _isHighSurrogate(line.codeUnitAt(end - 1)) &&
      _isLowSurrogate(line.codeUnitAt(end))) {
    end--;
  }
  return '${line.substring(0, end)}…';
}

bool _isHighSurrogate(int unit) => unit >= 0xD800 && unit <= 0xDBFF;

bool _isLowSurrogate(int unit) => unit >= 0xDC00 && unit <= 0xDFFF;

String? _firstMessage(List<dynamic> rows) {
  for (final row in rows) {
    if (row is! Map) continue;
    final message = row['msg'];
    if (message is String && message.isNotEmpty) return message;
  }
  return null;
}
