import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/parts/chat_data_part.dart';
import 'package:hermes_app/src/chat/page_link.dart';

Map<String, Object?> _ui(
  Object? type, [
  Map<String, Object?> fields = const {},
]) => {'type': type, ...fields};

void main() {
  group('ChatDataPart.parse', () {
    test('reads a complete card', () {
      final part = ChatDataPart.parse({
        'type': 'card',
        'title': 'Build',
        'body': 'Green',
        'facts': [
          {'label': 'Branch', 'value': 'main'},
          {'label': 'Commit', 'value': '4f2a'},
        ],
        'link': {'url': 'https://example.com/build', 'title': 'Builds'},
      });

      expect(part, isA<ChatCardPart>());
      final card = part! as ChatCardPart;
      expect(card.type, 'card');
      expect(card.title, 'Build');
      expect(card.body, 'Green');
      expect(card.facts.map((f) => (f.label, f.value)), [
        ('Branch', 'main'),
        ('Commit', '4f2a'),
      ]);
      expect(card.link?.url, 'https://example.com/build');
      expect(card.link?.title, 'Builds');
    });

    test('every key of a card is optional', () {
      final card = ChatDataPart.parse({'type': 'card'})! as ChatCardPart;
      expect(card.title, isEmpty);
      expect(card.body, isEmpty);
      expect(card.facts, isEmpty);
      expect(card.link, isNull);
      expect(card.isEmpty, isTrue);
    });

    test('reads facts in order', () {
      final part =
          ChatDataPart.parse({
                'type': 'facts',
                'rows': [
                  {'label': 'Branch', 'value': 'main'},
                  {'label': 'Commit', 'value': '4f2a'},
                ],
              })!
              as ChatFactsPart;
      expect(part.rows.map((f) => f.label), ['Branch', 'Commit']);
    });

    test('a facts part without rows parses', () {
      final part = ChatDataPart.parse({'type': 'facts'})! as ChatFactsPart;
      expect(part.rows, isEmpty);
    });

    test('reads a table with its header and rows', () {
      final part =
          ChatDataPart.parse({
                'type': 'table',
                'columns': ['Name', 'Status'],
                'rows': [
                  ['build', 'green'],
                ],
              })!
              as ChatTablePart;
      expect(part.columns, ['Name', 'Status']);
      expect(part.rows, [
        ['build', 'green'],
      ]);

      final zero =
          ChatDataPart.parse({
                'type': 'table',
                'rows': [<Object?>[]],
              })!
              as ChatTablePart;
      expect(zero.isEmpty, isTrue);
      expect(zero.width, 0);
    });

    test('reads options with an id, label and description', () {
      final part =
          ChatDataPart.parse({
                'type': 'options',
                'prompt': 'Retry the build?',
                'options': [
                  {'id': 'retry', 'label': 'Retry', 'description': 'Runs it'},
                  {'id': 'skip', 'label': 'Skip'},
                ],
              })!
              as ChatOptionsPart;
      expect(part.prompt, 'Retry the build?');
      expect(part.options.map((o) => (o.id, o.label, o.description)), [
        ('retry', 'Retry', 'Runs it'),
        ('skip', 'Skip', ''),
      ]);
    });

    test('reads progress with a percentage and step states', () {
      final part =
          ChatDataPart.parse({
                'type': 'progress',
                'label': 'Deploying',
                'percent': 40,
                'steps': [
                  {'label': 'Fetch', 'state': 'done'},
                  {'label': 'Build', 'state': 'active'},
                  {'label': 'Ship', 'state': 'pending'},
                  {'label': 'Verify'},
                ],
              })!
              as ChatProgressPart;
      expect(part.label, 'Deploying');
      expect(part.percent, 40);
      expect(part.fraction, closeTo(0.4, 0.0001));
      expect(part.steps.map((s) => (s.label, s.state)), [
        ('Fetch', ChatDataStepState.done),
        ('Build', ChatDataStepState.active),
        ('Ship', ChatDataStepState.pending),
        ('Verify', ChatDataStepState.pending),
      ]);
    });

    test('reads a link part', () {
      final part =
          ChatDataPart.parse({
                'type': 'link',
                'url': 'https://example.com/build',
                'title': 'Builds',
                'description': 'The latest run',
              })!
              as ChatLinkPart;
      expect(part.link.title, 'Builds');
      expect(part.link.description, 'The latest run');
      expect(part.link.page.opens, isTrue);
    });

    test('rejects anything that is not an object with a known type', () {
      for (final value in <Object?>[
        null,
        '',
        'card',
        7,
        [],
        [
          {'type': 'card'},
        ],
        {},
        {'type': null},
        {'type': 7},
        {'type': 'chart'},
        {'type': 'CARD'},
        {'type': 'card', 'title': 7},
        {'type': 'card', 'facts': {}},
        {
          'type': 'card',
          'facts': ['nope'],
        },
        {
          'type': 'card',
          'facts': [
            {'label': 1},
          ],
        },
        {'type': 'card', 'link': 'https://example.com'},
        {
          'type': 'card',
          'link': {'url': 1},
        },
        {'type': 'facts', 'rows': 'nope'},
        {'type': 'table', 'columns': 'nope'},
        {
          'type': 'table',
          'columns': [1],
        },
        {'type': 'table', 'rows': {}},
        {
          'type': 'table',
          'rows': [
            {'a': 'b'},
          ],
        },
        {
          'type': 'table',
          'rows': [
            ['ok', 1],
          ],
        },
        {'type': 'options', 'options': {}},
        {
          'type': 'options',
          'options': ['nope'],
        },
        {
          'type': 'options',
          'options': [
            {'label': 1},
          ],
        },
        {'type': 'progress', 'percent': '40'},
        {'type': 'progress', 'percent': -1},
        {'type': 'progress', 'percent': 101},
        {'type': 'progress', 'percent': double.nan},
        {'type': 'progress', 'percent': double.infinity},
        {'type': 'progress', 'percent': double.negativeInfinity},
        {'type': 'progress', 'steps': 'nope'},
        {
          'type': 'progress',
          'steps': ['nope'],
        },
        {
          'type': 'progress',
          'steps': [
            {'label': 'Fetch', 'state': 'skipped'},
          ],
        },
        {
          'type': 'progress',
          'steps': [
            {'label': 1},
          ],
        },
      ]) {
        expect(ChatDataPart.parse(value), isNull, reason: '$value');
      }
    });

    test('caps every list at its limit and rejects one more', () {
      final fact = {'label': 'L', 'value': 'V'};
      final row = ['one'];
      final option = {'id': 'i', 'label': 'L'};
      final step = {'label': 'L', 'state': 'done'};

      for (final (type, key, item, cap) in <(String, String, Object, int)>[
        ('card', 'facts', fact, kChatDataPartMaxFacts),
        ('facts', 'rows', fact, kChatDataPartMaxFacts),
        ('table', 'rows', row, kChatDataPartMaxRows),
        ('options', 'options', option, kChatDataPartMaxOptions),
        ('progress', 'steps', step, kChatDataPartMaxSteps),
      ]) {
        expect(
          ChatDataPart.parse(_ui(type, {key: List.filled(cap, item)})),
          isNotNull,
          reason: '$type at $cap',
        );
        expect(
          ChatDataPart.parse(_ui(type, {key: List.filled(cap + 1, item)})),
          isNull,
          reason: '$type at ${cap + 1}',
        );
      }

      expect(
        ChatDataPart.parse(
          _ui('table', {'columns': List.filled(kChatDataPartMaxColumns, 'c')}),
        ),
        isNotNull,
      );
      expect(
        ChatDataPart.parse(
          _ui('table', {
            'columns': List.filled(kChatDataPartMaxColumns + 1, 'c'),
          }),
        ),
        isNull,
      );
      expect(
        ChatDataPart.parse(
          _ui('table', {
            'rows': [List.filled(kChatDataPartMaxColumns, 'c')],
          }),
        ),
        isNotNull,
      );
      expect(
        ChatDataPart.parse(
          _ui('table', {
            'rows': [List.filled(kChatDataPartMaxColumns + 1, 'c')],
          }),
        ),
        isNull,
      );
    });

    test('caps every string at 2,000 characters', () {
      final max = 'a' * kChatDataPartMaxStringLength;
      final over = '${max}a';

      expect(ChatDataPart.parse(_ui('card', {'title': max})), isNotNull);
      expect(ChatDataPart.parse(_ui('card', {'title': over})), isNull);
      expect(
        ChatDataPart.parse(
          _ui('table', {
            'rows': [
              ['ok', over],
            ],
          }),
        ),
        isNull,
      );
      expect(
        ChatDataPart.parse(
          _ui('options', {
            'options': [
              {'label': over},
            ],
          }),
        ),
        isNull,
      );
      expect(ChatDataPart.parse(_ui('link', {'description': over})), isNull);
    });

    test('accepts the percent boundaries', () {
      for (final value in [0, 100, 0.0, 100.0, 40.5]) {
        expect(
          ChatDataPart.parse(_ui('progress', {'percent': value})),
          isNotNull,
          reason: '$value',
        );
      }
    });
  });

  group('link safety', () {
    ChatDataLink linkOf(String url) =>
        (ChatDataPart.parse({'type': 'link', 'url': url})! as ChatLinkPart)
            .link;

    test('an http or https address without credentials opens', () {
      expect(linkOf('https://example.com/a').page.opens, isTrue);
      expect(linkOf('http://example.com').page.opens, isTrue);
    });

    test('an address with credentials never opens and loses them', () {
      final link = linkOf('https://user:secret@example.com/path');
      expect(link.page.opens, isFalse);
      expect(link.page.kind, PageLinkKind.withCredentials);
      expect(link.page.copyText, 'https://example.com/path');
      expect(link.page.host, 'example.com');
    });

    test('another scheme never opens', () {
      for (final url in [
        'javascript:alert(1)',
        'file:///etc/passwd',
        'mailto:a@b.c',
      ]) {
        final link = linkOf(url);
        expect(link.page.opens, isFalse, reason: url);
        expect(link.page.uri, isNull, reason: url);
      }
    });
  });
}
