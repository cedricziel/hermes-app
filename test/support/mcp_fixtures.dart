import 'dart:convert';
import 'dart:typed_data';

/// A one-pixel PNG, as an MCP image item carries it: `data` is this string.
const mcpOnePixelPngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR42mPI798PAAMuAb5fTCJj'
    'AAAAAElFTkSuQmCC';

/// A 320 × 200 PNG of one colour, for the catalog: small enough to inline.
const mcpCatalogPngBase64 =
    'iVBORw0KGgoAAAANSUhEUgAAAUAAAADICAIAAAAWZq/8AAABvUlEQVR42u3TQQkAAAgEwctnGQsZ'
    '1hC+hIFJsLCpHuCpSAAGBgwMGBgMDBgYMDBgYDAwYGDAwGBgwMCAgQEDg4EBAwMGBgwMBgYMDBgY'
    'DAwYGDAwYGAwMGBgwMCAgcHAgIEBA4OBAQMDBgYMDAYGDAwYGAysAhgYMDBgYDAwYGDAwICBwcCA'
    'gQEDg4EBAwMGBgwMBgYMDBgYMDAYGDAwYGAwMGBgwMCAgcHAgIEBAwMGBgMDBgYMDAYGDAwYGDAw'
    'GBgwMGBgMDBgYMDAgIHBwICBAQMDBgYDAwYGDAwGBgwMGBgwMBgYMDBgYMDAYGDAwICBwcCAgQED'
    'AwYGAwMGBgwMGBgMDBgYMDAYGDAwYGDAwGBgwMCAgcHAgIEBAwMGBgMDBgYMDBgYDAwYGDAwGBgw'
    'MGBgwMBgYMDAgIEBA4OBAQMDBgYDAwYGDAwYGAwMGBgwMBhYBTAwYGDAwGBgwMCAgQEDg4EBAwMG'
    'BgMDBgYMDBgYDAwYGDAwYGAwMGBgwMBgYMDAgIEBA4OBAQMDBgYMDAYGDAwYGAwMGBgwMGBgMDBg'
    'YMDAYGDAwICBAQODgQEDAwYGDAwGBgwMXCz7pRWEN0V6+AAAAABJRU5ErkJggg==';

/// A PNG signature and IHDR that claim [width] × [height], without pixels:
/// enough for the app's header-only image size check.
String mcpPngHeaderBase64(int width, int height) =>
    base64Encode(_pngHeaderBytes(width, height));

/// A valid PNG header padded with zeros to [decodedBytes], so the header's
/// size check passes and only the decoded byte cap can refuse it.
String mcpPaddedPngBase64(int width, int height, int decodedBytes) {
  final header = _pngHeaderBytes(width, height);
  final bytes = Uint8List(decodedBytes)..setRange(0, header.length, header);
  return base64Encode(bytes);
}

List<int> _pngHeaderBytes(int width, int height) => [
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0,
  0,
  0,
  13,
  0x49,
  0x48,
  0x44,
  0x52,
  ..._be32(width),
  ..._be32(height),
  8,
  2,
  0,
  0,
  0,
];

List<int> _be32(int value) => [
  value >> 24 & 0xFF,
  value >> 16 & 0xFF,
  value >> 8 & 0xFF,
  value & 0xFF,
];

/// A CallToolResult with [content], and `isError` when given.
Map<String, Object?> mcpCallResult(
  List<Object?> content, {
  bool? isError,
  Map<String, Object?>? structuredContent,
}) => {
  'content': content,
  'isError': ?isError,
  'structuredContent': ?structuredContent,
};

/// One text content item.
Map<String, Object?> mcpText(String text) => {'type': 'text', 'text': text};

/// One image content item.
Map<String, Object?> mcpImage(String data, {String mimeType = 'image/png'}) => {
  'type': 'image',
  'data': data,
  'mimeType': mimeType,
};

/// One embedded resource content item.
Map<String, Object?> mcpResource({
  String uri = 'https://example.com/data',
  String? mimeType,
  String? text,
  String? blob,
  String? title,
}) => {
  'type': 'resource',
  'resource': {
    'uri': uri,
    'mimeType': ?mimeType,
    'text': ?text,
    'blob': ?blob,
    'title': ?title,
  },
};
