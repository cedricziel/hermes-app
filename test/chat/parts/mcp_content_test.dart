import 'dart:convert';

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
    test('keeps an inline PNG as base64, not as decoded bytes', () {
      final result = parseMcpContent(
        mcpCallResult([mcpImage(mcpOnePixelPngBase64)]),
      );

      final image = result!.items.single as McpImageItem;
      expect(image.data, mcpOnePixelPngBase64);
      expect(image.mimeType, 'image/png');
    });

    test('keeps malformed base64 for the mounted view to refuse', () {
      // The parse decodes nothing: a malformed image is one the view draws as
      // its couldn't-load note, so a collapsed card never decodes anything.
      final result = parseMcpContent(
        mcpCallResult([mcpImage('not base64 !!!')]),
      );

      expect(result!.items.single, isA<McpImageItem>());
      expect(result.omitted, 0);
      expect(decodeMcpImage('not base64 !!!'), isNull);
    });

    test('an image with a non-image MIME type is one generic line', () {
      for (final mime in ['audio/mpeg', 'text/html']) {
        final result = parseMcpContent(
          mcpCallResult([mcpImage(mcpOnePixelPngBase64, mimeType: mime)]),
        );

        final item = result!.items.single;
        expect(item, isA<McpUnsupportedItem>(), reason: mime);
        expect((item as McpUnsupportedItem).label, mime, reason: mime);
        expect(result.omitted, 0, reason: mime);
      }
    });

    test('an image with no data is one generic line', () {
      final result = parseMcpContent(
        mcpCallResult([
          {'type': 'image', 'mimeType': 'image/png'},
        ]),
      );

      final item = result!.items.single;
      expect(item, isA<McpUnsupportedItem>());
      expect((item as McpUnsupportedItem).label, 'image/png');
      expect(result.omitted, 0);
    });

    test('omits an image whose encoded form is over the cap', () {
      // Bites on its own: without the pre-decode bound the item would be kept
      // (the parse no longer decodes it) and only the view would refuse it.
      final result = parseMcpContent(
        mcpCallResult([mcpImage('A' * (kMcpMaxImageBytes * 2))]),
      );

      expect(result!.items, isEmpty);
      expect(result.omitted, 1);
    });

    test('decodeMcpImage refuses a payload without an image header', () {
      expect(decodeMcpImage(base64Encode(List.filled(64, 7))), isNull);
    });

    test('decodeMcpImage refuses a valid image padded over 5 MB', () {
      // The header claims 1 x 1, so the pixel check passes; only the decoded
      // byte cap can refuse it.
      expect(
        decodeMcpImage(mcpPaddedPngBase64(1, 1, kMcpMaxImageBytes + 1)),
        isNull,
      );
    });

    test('decodeMcpImage refuses an image claiming more than 25 MP', () {
      // 6000 x 5000 = 30 MP, under 5 MB as a header and inside the encoded
      // cap: only the pixel check refuses it.
      expect(decodeMcpImage(mcpPngHeaderBase64(6000, 5000)), isNull);
      expect(decodeMcpImage(mcpPngHeaderBase64(500, 500)), isNotNull);
    });

    test('keeps an image claiming 30 MP for the view to refuse', () {
      // The parse's only image cap is the encoded length, so this item is
      // kept; the mounted view refuses it and says so, uncounted.
      final result = parseMcpContent(
        mcpCallResult([mcpImage(mcpPngHeaderBase64(6000, 5000))]),
      );

      expect(result!.items.single, isA<McpImageItem>());
      expect(result.omitted, 0);
    });

    test('decodeMcpImage accepts base64 that carries whitespace', () {
      final spaced = mcpOnePixelPngBase64.replaceAllMapped(
        RegExp('.{20}'),
        (match) => '${match[0]}\n',
      );

      expect(decodeMcpImage(spaced), isNotNull);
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

      final image = result!.items.single as McpImageItem;
      expect(image.mimeType, 'image/png');
      expect(image.data, mcpOnePixelPngBase64);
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

    test('a text/html resource with no body is one generic line', () {
      final result = parseMcpContent(
        mcpCallResult([mcpResource(mimeType: 'text/html')]),
      );

      expect((result!.items.single as McpUnsupportedItem).label, 'text/html');
      expect(result.omitted, 0);
    });

    test('an image resource with no body is one generic line', () {
      final result = parseMcpContent(
        mcpCallResult([mcpResource(mimeType: 'image/png')]),
      );

      expect((result!.items.single as McpUnsupportedItem).label, 'image/png');
      expect(result.omitted, 0);
    });

    test('a JSON resource with no body is one generic line', () {
      final result = parseMcpContent(
        mcpCallResult([mcpResource(mimeType: 'application/json')]),
      );

      expect(
        (result!.items.single as McpUnsupportedItem).label,
        'application/json',
      );
      expect(result.omitted, 0);
    });

    test('a resource whose blob is not base64 is one generic line', () {
      for (final mime in ['text/html', 'application/json']) {
        final result = parseMcpContent(
          mcpCallResult([mcpResource(mimeType: mime, blob: 'not base64 !!!')]),
        );

        expect(
          (result!.items.single as McpUnsupportedItem).label,
          mime,
          reason: mime,
        );
        expect(result.omitted, 0, reason: mime);
      }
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

    test('a deeply nested JSON resource is one line, quickly', () {
      final deep = '${'[' * 40000}0${']' * 40000}';
      final stopwatch = Stopwatch()..start();

      final result = parseMcpContent(
        mcpCallResult([mcpResource(mimeType: 'application/json', text: deep)]),
      );
      stopwatch.stop();

      expect(
        (result!.items.single as McpUnsupportedItem).label,
        'application/json',
      );
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 2)));
    });

    test('an unsupported resource label never shows credentials', () {
      final result = parseMcpContent(
        mcpCallResult([
          mcpResource(uri: 'https://user:secret@example.com/report', text: 'x'),
        ]),
      );

      final label = (result!.items.single as McpUnsupportedItem).label;
      expect(label, contains('example.com'));
      expect(label, contains('/report'));
      expect(label, isNot(contains('secret')));
      expect(label, isNot(contains('user')));
    });

    test('an address PageLink cannot read shows nothing of itself', () {
      for (final uri in [
        'https://user:p@ss@example.com/report',
        'ui://user:p@ss@host/cart',
      ]) {
        final result = parseMcpContent(
          mcpCallResult([mcpResource(uri: uri, text: 'x')]),
        );

        final item = result!.items.single;
        expect(item, isA<McpUnsupportedItem>(), reason: uri);
        final label = (item as McpUnsupportedItem).label;
        expect(label, isEmpty, reason: uri);
      }
    });

    test('a ui resource card address never shows credentials', () {
      final result = parseMcpContent(
        mcpCallResult([mcpResource(uri: 'ui://user:secret@checkout/cart')]),
      );

      final item = result!.items.single as McpResourceItem;
      expect(item.uri, 'ui://checkout/cart');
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
