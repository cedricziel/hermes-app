import 'dart:convert';
import 'dart:typed_data';

import '../../image_size.dart' show claimedPixels;
import '../../page_link.dart';
import '../../tool_value_language.dart'
    show jsonNestingDepth, kToolJsonTreeMaxDepth;

/// The most content items of one MCP call result that are drawn.
const int kMcpMaxContentItems = 20;

/// The most characters one text or HTML item may hold: 2 MB.
const int kMcpMaxTextLength = 2 * 1024 * 1024;

/// The most bytes one image may take once decoded: 5 MB.
const int kMcpMaxImageBytes = 5 * 1024 * 1024;

/// The most characters of JSON one resource may hold: 200 KB.
const int kMcpMaxJsonLength = 200 * 1024;

/// The most pixels an inline image may claim, as a remote tool image may.
const int kMcpMaxImagePixels = 25 * 1000 * 1000;

/// The most characters a label of an unsupported item keeps.
const int _maxLabelLength = 120;

/// The most characters a resource title keeps.
const int _maxTitleLength = 200;

/// One item of an MCP call result, read into what the card draws. Plain data:
/// nothing here fetches, executes or stores anything.
sealed class McpContentItem {
  const McpContentItem();
}

/// A `text` item: the server's own words, drawn as text.
class McpTextItem extends McpContentItem {
  const McpTextItem(this.text);

  final String text;
}

/// An image: its base64 `data`, drawn by the view that decodes it while it is
/// mounted. The parse never holds the decoded bytes.
class McpImageItem extends McpContentItem {
  const McpImageItem({required this.data, this.mimeType = ''});

  /// The base64 the result carried, unchanged: the tool result already holds
  /// it, so the card does not keep a second copy of the picture.
  final String data;

  final String mimeType;
}

/// An HTML resource, an MCP app: the card opens the artifact viewer on this
/// source.
class McpAppItem extends McpContentItem {
  const McpAppItem({
    required this.html,
    this.title,
    this.uri = '',
    this.mimeType = 'text/html',
  });

  final String html;

  /// The resource's own title, when it named one.
  final String? title;

  final String uri;
  final String mimeType;
}

/// A JSON resource, pretty-printed for the existing JSON body.
class McpJsonItem extends McpContentItem {
  const McpJsonItem(this.text);

  final String text;
}

/// A `ui://` resource with no inline body: only its address is known, so it is
/// named and copied, never loaded.
class McpResourceItem extends McpContentItem {
  const McpResourceItem({required this.uri, this.mimeType = ''});

  final String uri;
  final String mimeType;
}

/// A content item of a type the app has no view for: one generic line names it
/// and the rest of the result still draws.
class McpUnsupportedItem extends McpContentItem {
  const McpUnsupportedItem({this.label = ''});

  /// The item's type, MIME type or address, shortened; empty when it named
  /// none.
  final String label;
}

/// What one MCP call result holds for the card.
class McpContentResult {
  const McpContentResult({
    this.items = const [],
    this.omitted = 0,
    this.isError = false,
  });

  /// The items to draw, in the order the result held them.
  final List<McpContentItem> items;

  /// How many items were over a cap or could not be read: noted, not drawn.
  final int omitted;

  /// The server reported the call as failed (`isError`).
  final bool isError;

  /// Whether the result has anything to draw, a lone omission note included.
  bool get isEmpty => items.isEmpty && omitted == 0 && !isError;
}

/// Reads an MCP CallToolResult from a decoded tool result, or null when
/// [json] is not one.
///
/// The result is the object itself, its `result` or its `structuredContent`,
/// or the `result.structuredContent` pair. A `content` array counts as an MCP
/// result only when it holds a known item type or its object names `isError`
/// or `structuredContent`, so an ordinary result that happens to have a
/// `content` list keeps its generic body. Never throws.
McpContentResult? parseMcpContent(Object? json) {
  final found = _callResultOf(json);
  if (found == null) return null;
  final content = found.map['content'];
  if (content is! List) return null;
  if (!content.any(_isKnownItem) &&
      !found.map.containsKey('isError') &&
      !found.map.containsKey('structuredContent')) {
    return null;
  }
  final items = <McpContentItem>[];
  var omitted = 0;
  for (final raw in content) {
    if (items.length >= kMcpMaxContentItems) {
      omitted++;
      continue;
    }
    final item = _readItem(raw);
    if (item == null) {
      omitted++;
    } else {
      items.add(item);
    }
  }
  return McpContentResult(
    items: items,
    omitted: omitted,
    isError: found.isError,
  );
}

/// A call result found in [json], and whether the result it came from said
/// `isError`.
class _Found {
  const _Found(this.map, this.isError);

  final Map<String, Object?> map;
  final bool isError;
}

/// The first object at most two levels deep that holds a `content` array: the
/// result, its `result` or `structuredContent`, or the pair of the two.
_Found? _callResultOf(Object? json, [int depth = 0]) {
  final map = _mapOrNull(json);
  if (map == null) return null;
  if (map['content'] is List) {
    return _Found(map, map['isError'] == true);
  }
  if (depth >= 2) return null;
  for (final key in const ['result', 'structuredContent']) {
    final nested = _callResultOf(map[key], depth + 1);
    if (nested == null) continue;
    return _Found(nested.map, nested.isError || map['isError'] == true);
  }
  return null;
}

bool _isKnownItem(Object? raw) => switch (_mapOrNull(raw)?['type']) {
  'text' || 'image' || 'resource' => true,
  _ => false,
};

/// One item, or null when it is over a cap or cannot be read and so is
/// omitted.
McpContentItem? _readItem(Object? raw) {
  final map = _mapOrNull(raw);
  if (map == null) return const McpUnsupportedItem();
  final type = map['type'];
  return switch (type) {
    'text' => _textItem(map),
    'image' => _imageItem(map),
    'resource' => _resourceItem(map),
    _ => McpUnsupportedItem(label: type is String ? _shorten(type) : ''),
  };
}

McpContentItem? _textItem(Map<String, Object?> map) {
  final text = map['text'];
  if (text is! String) return const McpUnsupportedItem(label: 'text');
  if (text.length > kMcpMaxTextLength) return null;
  return McpTextItem(text);
}

McpContentItem? _imageItem(Map<String, Object?> map) {
  final mime = _mimeHead(map['mimeType']);
  if (mime.isNotEmpty && !mime.startsWith('image/')) {
    return McpUnsupportedItem(label: _shorten(mime));
  }
  final data = map['data'];
  if (data is! String) {
    return McpUnsupportedItem(label: mime.isEmpty ? 'image' : _shorten(mime));
  }
  if (!_withinEncodedImageCap(data)) return null;
  return McpImageItem(data: data, mimeType: mime);
}

McpContentItem? _resourceItem(Map<String, Object?> item) {
  final resource = _mapOrNull(item['resource']);
  if (resource == null) return const McpUnsupportedItem(label: 'resource');
  final uri = mcpAddressText(_trimmed(resource['uri']));
  final mime = _mimeHead(resource['mimeType']);
  final text = resource['text'];
  final blob = resource['blob'];
  final hasText = text is String;
  final hasBlob = blob is String;
  if (uri.startsWith('ui://') && !hasText && !hasBlob) {
    return McpResourceItem(uri: uri, mimeType: mime);
  }
  if (mime == 'text/html') {
    final String? html;
    if (hasText) {
      if (text.length > kMcpMaxTextLength) return null;
      html = text;
    } else {
      final decoded = _textOfBlob(blob);
      if (decoded.overCap) return null;
      html = decoded.text;
    }
    if (html == null) return const McpUnsupportedItem(label: 'text/html');
    return McpAppItem(
      html: html,
      title: _resourceTitle(resource),
      uri: uri,
      mimeType: mime,
    );
  }
  if (mime.startsWith('image/')) {
    final data = hasBlob ? blob : text;
    if (data is! String) return McpUnsupportedItem(label: _shorten(mime));
    if (!_withinEncodedImageCap(data)) return null;
    return McpImageItem(data: data, mimeType: mime);
  }
  if (mime == 'application/json') {
    final String? raw;
    if (hasText) {
      raw = text;
    } else {
      final decoded = _textOfBlob(blob);
      if (decoded.overCap) return null;
      raw = decoded.text;
    }
    if (raw == null) {
      return const McpUnsupportedItem(label: 'application/json');
    }
    if (raw.length > kMcpMaxJsonLength) return null;
    return _jsonItem(raw);
  }
  // A text resource of another type has no view: one generic line names it.
  return McpUnsupportedItem(label: _shorten(mime.isEmpty ? uri : mime));
}

/// A JSON resource's text as the JSON body, or one generic line when it cannot
/// be read or nests deeper than the app decodes anywhere else.
McpContentItem? _jsonItem(String raw) {
  // Checked before anything is decoded: a payload of tens of thousands of
  // nested arrays overflows `jsonDecode`'s stack, which is an `Error`, not a
  // `FormatException`.
  if (jsonNestingDepth(raw) > kToolJsonTreeMaxDepth) {
    return const McpUnsupportedItem(label: 'application/json');
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    return const McpUnsupportedItem(label: 'application/json');
  } on StackOverflowError {
    // The depth check should have caught it; a payload it misreads must not
    // take the card down.
    return const McpUnsupportedItem(label: 'application/json');
  }
  final String pretty;
  try {
    pretty = const JsonEncoder.withIndent('  ').convert(decoded);
  } on JsonUnsupportedObjectError {
    // A number JSON cannot write, such as a non-finite one.
    return const McpUnsupportedItem(label: 'application/json');
  } on StackOverflowError {
    return const McpUnsupportedItem(label: 'application/json');
  }
  if (pretty.length > kMcpMaxJsonLength) return null;
  return McpJsonItem(pretty);
}

/// The decoded bytes of an inline MCP image, or null when it is too large, is
/// not base64, or does not claim a size in the app's pixel cap.
///
/// The parse keeps only the base64 text; the view that draws an image calls
/// this while it is mounted, so a collapsed card decodes nothing.
Uint8List? decodeMcpImage(String data) {
  if (!_withinEncodedImageCap(data)) return null;
  final cleaned = _withoutWhitespace(data);
  if (cleaned.isEmpty) return null;
  final Uint8List bytes;
  try {
    bytes = base64Decode(cleaned);
  } on FormatException {
    return null;
  }
  if (bytes.length > kMcpMaxImageBytes) return null;
  final pixels = claimedPixels(bytes);
  if (pixels == null || pixels > kMcpMaxImagePixels) return null;
  return bytes;
}

/// Whether [data]'s encoded form can hold at most [kMcpMaxImageBytes] decoded
/// bytes, so an oversized image is refused before anything is decoded.
bool _withinEncodedImageCap(String data) => data.length <= _maxImageBase64Chars;

/// An address from an MCP resource as the card may show and copy it: only
/// [PageLink]'s safe text, so an address it cannot read (a second `@` in the
/// authority included) never passes through as written.
String mcpAddressText(String address) {
  final text = address.trim();
  final link = PageLink.parse(text);
  if (link.kind == PageLinkKind.web) return link.copyText ?? text;
  // A web address keeps its path without its credentials. Another scheme has
  // no copy form of its own, so its address is read once more only while the
  // URI parses and the result is free of credentials; otherwise its host.
  if (link.hasCredentials) {
    final copy = link.copyText;
    if (copy != null) return copy;
    final uri = Uri.tryParse(text);
    if (uri != null) {
      final stripped = uri.replace(userInfo: '').toString().trim();
      if (!stripped.contains('@')) return stripped;
    }
    return link.host;
  }
  // A host was read, so the address had no credentials: the text is its own
  // safe form. Without one, only PageLink's capped, credential-free path.
  return link.host.isEmpty ? link.path : text;
}

/// A resource's text from its base64 `blob`, and whether a cap refused it
/// rather than there being nothing readable (which draws the generic line).
({String? text, bool overCap}) _textOfBlob(Object? blob) {
  if (blob is! String) return (text: null, overCap: false);
  final cleaned = _withoutWhitespace(blob);
  if (cleaned.isEmpty) return (text: null, overCap: false);
  if (cleaned.length > _maxTextBase64Chars) {
    return (text: null, overCap: true);
  }
  try {
    final bytes = base64Decode(cleaned);
    if (bytes.length > kMcpMaxTextLength) {
      return (text: null, overCap: true);
    }
    return (text: utf8.decode(bytes, allowMalformed: true), overCap: false);
  } on FormatException {
    return (text: null, overCap: false);
  }
}

/// The most base64 characters a 5 MB image can take, with room for padding.
const int _maxImageBase64Chars = (kMcpMaxImageBytes + 2) ~/ 3 * 4 + 4;

/// The most base64 characters a 2 MB text can take, with room for padding.
const int _maxTextBase64Chars = (kMcpMaxTextLength + 2) ~/ 3 * 4 + 4;

final _whitespace = RegExp(r'\s');

String _withoutWhitespace(String value) =>
    value.contains(_whitespace) ? value.replaceAll(_whitespace, '') : value;

Map<String, Object?>? _mapOrNull(Object? value) {
  if (value is! Map) return null;
  final out = <String, Object?>{};
  for (final entry in value.entries) {
    final key = entry.key;
    if (key is! String) return null;
    out[key] = entry.value;
  }
  return out;
}

/// The MIME type without its parameters, lowercased; empty when none is named.
String _mimeHead(Object? value) {
  if (value is! String) return '';
  return value.split(';').first.trim().toLowerCase();
}

String _trimmed(Object? value) => value is String ? value.trim() : '';

String? _resourceTitle(Map<String, Object?> resource) {
  final raw = resource['title'] ?? resource['name'];
  if (raw is! String) return null;
  final title = raw.trim();
  if (title.isEmpty || title.length > _maxTitleLength) return null;
  return title;
}

String _shorten(String value) => value.length <= _maxLabelLength
    ? value
    : value.substring(0, _maxLabelLength);
