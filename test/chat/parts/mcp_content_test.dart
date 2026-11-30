import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/parts/mcp/mcp_content.dart';

import '../../support/mcp_fixtures.dart';

Map<String, Object?> _textResult(String text) => mcpCallResult([mcpText(text)]);

void main() {
  group('CallToolResult shapes', () {
    test('reads a direct content array', () {
      final result = parseMcpContent(_textResult('Done'));

      expect(result, isNotNull);
      expect(result!.items, hasLength(1));
      expect((result.items.single as McpTextItem).text, 'Done');
      expect(result.omitted, 0);
      expect(result.isError, isFalse);
    });

    test('reads a nested result, structuredContent or the pair', () {
      final content = mcpCallResult([mcpText('Done')]);
      for (final json in <Map<String, Object?>>[
        {'result': content},
        {'structuredContent': content},
        {
          'result': {'structuredContent': content},
        },
      ]) {
        final result = parseMcpContent(json);
        expect(result, isNotNull, reason: '$json');
        expect((result!.items.single as McpTextItem).text, 'Done');
      }
    });

    test('reads isError from the result holding the content', () {
      final result = parseMcpContent({
        'result': mcpCallResult([mcpText('Failed')], isError: true),
      });

      expect(result!.isError, isTrue);
    });

    test('a content list of another shape is not an MCP result', () {
      expect(
        parseMcpContent({
          'content': ['a', 'b'],
        }),
        isNull,
      );
      expect(
        parseMcpContent({
          'content': [
            {'value': 1},
          ],
        }),
        isNull,
      );
    });

    test('a result without a content array is not an MCP result', () {
      for (final json in <Object?>[
        {'content': 'text'},
        {'ok': true},
        'plain',
        null,
        [
          {'type': 'text', 'text': 'Done'},
        ],
      ]) {
        expect(parseMcpContent(json), isNull, reason: '$json');
      }
    });

    test(
      'an isError result with only unknown items is still an MCP result',
      () {
        final result = parseMcpContent({
          'content': [
            {'type': 'audio', 'data': 'AAAA'},
          ],
          'isError': true,
        });

        expect(result!.isError, isTrue);
        expect(result.items.single, isA<McpUnsupportedItem>());
      },
    );
  });

  group('text', () {
    test('keeps a lone surrogate for the view to sanitise', () {
      final result = parseMcpContent(_textResult('half \ud800 here'));

      expect((result!.items.single as McpTextItem).text, 'half \ud800 here');
    });

    test('a text item without text is a generic line', () {
      final result = parseMcpContent(
        mcpCallResult([
          {'type': 'text'},
        ]),
      );

      expect(result!.items.single, isA<McpUnsupportedItem>());
    });

    test('a text over 2 MB is omitted', () {
      final result = parseMcpContent(
        _textResult('x' * (kMcpMaxTextLength + 1)),
      );

      expect(result!.items, isEmpty);
      expect(result.omitted, 1);
    });

    test('draws at most 20 items and counts the rest', () {
      final result = parseMcpContent(
        mcpCallResult([for (var i = 0; i < 21; i++) mcpText('$i')]),
      );

      expect(result!.items, hasLength(kMcpMaxContentItems));
      expect(result.omitted, 1);
    });
  });

  group('image', () {
    test('decodes an inline PNG', () {
      final result = parseMcpContent(
        mcpCallResult([mcpImage(mcpOnePixelPngBase64)]),
      );

      final image = result!.items.single as McpImageItem;
      expect(image.bytes, isNotEmpty);
      expect(image.mimeType, 'image/png');
    });

    test('decodes base64 that carries whitespace', () {
      final spaced = mcpOnePixelPngBase64.replaceAllMapped(
        RegExp('.{20}'),
        (match) => '${match[0]}\n',
      );

      final result = parseMcpContent(mcpCallResult([mcpImage(spaced)]));

      expect(result!.items.single, isA<McpImageItem>());
    });

    test('omits malformed base64 and a non-image MIME type', () {
      for (final json in <Map<String, Object?>>[
        mcpCallResult([mcpImage('not base64 !!!')]),
        mcpCallResult([mcpImage(mcpOnePixelPngBase64, mimeType: 'audio/mpeg')]),
        mcpCallResult([mcpImage(mcpOnePixelPngBase64, mimeType: 'text/html')]),
      ]) {
        final result = parseMcpContent(json);
        expect(result!.items, isEmpty, reason: '$json');
        expect(result.omitted, 1, reason: '$json');
      }
    });

    test('omits bytes that are not an image with a size header', () {
      final result = parseMcpContent(
        mcpCallResult([mcpImage(base64Encode(List.filled(64, 7)))]),
      );

      expect(result!.items, isEmpty);
      expect(result.omitted, 1);
    });

    test('omits an image over 5 MB decoded', () {
      final over = base64Encode(Uint8List(kMcpMaxImageBytes + 1));

      final result = parseMcpContent(mcpCallResult([mcpImage(over)]));

      expect(result!.items, isEmpty);
      expect(result.omitted, 1);
    });

    test('omits an image whose encoded form is over the cap', () {
      final result = parseMcpContent(
        mcpCallResult([mcpImage('A' * (kMcpMaxImageBytes * 2))]),
      );

      expect(result!.items, isEmpty);
      expect(result.omitted, 1);
    });
  });

  group('resources', () {
    test('an HTML resource is an app card', () {
      final result = parseMcpContent(
        mcpCallResult([
          mcpResource(
            mimeType: 'text/html;profile=mcp-app',
            text: '<h1>App</h1>',
            title: 'Checkout',
          ),
        ]),
      );

      final app = result!.items.single as McpAppItem;
      expect(app.html, '<h1>App</h1>');
      expect(app.title, 'Checkout');
      expect(app.mimeType, 'text/html');
    });

    test('an HTML blob decodes to the app source', () {
      final result = parseMcpContent(
        mcpCallResult([
          mcpResource(
            uri: 'ui://checkout',
            mimeType: 'text/html',
            blob: base64Encode(utf8.encode('<p>Hello</p>')),
          ),
        ]),
      );

      expect((result!.items.single as McpAppItem).html, '<p>Hello</p>');
    });

    test('an HTML resource over 2 MB is omitted', () {
      final result = parseMcpContent(
        mcpCallResult([
          mcpResource(
            uri: 'ui://big',
            mimeType: 'text/html',
            text: 'x' * (kMcpMaxTextLength + 1),
          ),
        ]),
      );

      expect(result!.items, isEmpty);
      expect(result.omitted, 1);
    });

    test('an image resource is a tile from its blob', () {
      final result = parseMcpContent(
        mcpCallResult([
          mcpResource(mimeType: 'image/png', blob: mcpOnePixelPngBase64),
        ]),
      );

      expect((result!.items.single as McpImageItem).mimeType, 'image/png');
    });

    test('a JSON resource is the JSON body', () {
      final result = parseMcpContent(
        mcpCallResult([
          mcpResource(mimeType: 'application/json', text: '{"a":1}'),
        ]),
      );

      final json = result!.items.single as McpJsonItem;
      expect(json.text, '{\n  "a": 1\n}');
    });

    test('a JSON resource over 200 KB is omitted', () {
      final big = '{"a":"${'x' * kMcpMaxJsonLength}"}';

      final result = parseMcpContent(
        mcpCallResult([mcpResource(mimeType: 'application/json', text: big)]),
      );

      expect(result!.items, isEmpty);
      expect(result.omitted, 1);
    });

    test('invalid JSON is a generic line', () {
      final result = parseMcpContent(
        mcpCallResult([
          mcpResource(mimeType: 'application/json', text: '{nope'),
        ]),
      );

      final item = result!.items.single;
      expect(item, isA<McpUnsupportedItem>());
      expect((item as McpUnsupportedItem).label, 'application/json');
    });

    test('a ui resource without a body is a copy-only card', () {
      final result = parseMcpContent(
        mcpCallResult([mcpResource(uri: 'ui://checkout/cart')]),
      );

      final item = result!.items.single as McpResourceItem;
      expect(item.uri, 'ui://checkout/cart');
    });

    test('a resource of another MIME type names it in one line', () {
      final result = parseMcpContent(
        mcpCallResult([mcpResource(mimeType: 'application/pdf', text: 'x')]),
      );

      expect(
        (result!.items.single as McpUnsupportedItem).label,
        'application/pdf',
      );
    });

    test('a resource without an object is a generic line', () {
      final result = parseMcpContent(
        mcpCallResult([
          {'type': 'resource'},
        ]),
      );

      expect((result!.items.single as McpUnsupportedItem).label, 'resource');
    });
  });

  group('unknown items', () {
    test('an unknown type is one generic line that still draws the rest', () {
      final result = parseMcpContent(
        mcpCallResult([
          {'type': 'audio', 'data': 'AAAA'},
          mcpText('after'),
        ]),
      );

      expect((result!.items.first as McpUnsupportedItem).label, 'audio');
      expect((result.items.last as McpTextItem).text, 'after');
    });

    test('an entry that is not an object is one generic line', () {
      final result = parseMcpContent(mcpCallResult([42, mcpText('after')]));

      expect(result!.items.first, isA<McpUnsupportedItem>());
      expect(result.omitted, 0);
    });
  });
}
