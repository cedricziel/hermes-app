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
