import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/parts/chat_data_part.dart';
import 'package:hermes_app/src/chat/parts/chat_data_part_ingress.dart';

ToolCall _call(
  Object? resultData, {
  ToolCallStatus status = ToolCallStatus.completed,
  String result = '',
  bool preparing = false,
}) => ToolCall(
  name: 'plugin_render',
  summary: '',
  resultData: resultData,
  status: status,
  result: result,
  preparing: preparing,
);

void main() {
  group('resolveChatDataPart', () {
    test('reads a part from a tool result object', () {
      final resolution = resolveChatDataPart(
        _call({
          'ok': true,
          'ui': {'type': 'card', 'title': 'Build'},
        }),
      );

      expect(resolution.outcome, ChatDataPartOutcome.rendered);
      expect(resolution.type, 'card');
      expect((resolution.part! as ChatCardPart).title, 'Build');
    });

    test('reads a part from a result that arrived as JSON text', () {
      final resolution = resolveChatDataPart(
        _call(
          null,
          result: jsonEncode({
            'ui': {
              'type': 'facts',
              'rows': [
                {'label': 'Branch', 'value': 'main'},
              ],
            },
          }),
        ),
      );

      expect(resolution.outcome, ChatDataPartOutcome.rendered);
      expect(resolution.part, isA<ChatFactsPart>());
    });

    test('a tool result without a ui object records nothing', () {
      for (final result in <Object?>[
        {'ok': true},
        'plain text',
        null,
        [1, 2, 3],
      ]) {
        final resolution = resolveChatDataPart(_call(result));
        expect(resolution.part, isNull, reason: '$result');
        expect(resolution.outcome, isNull, reason: '$result');
      }
    });

    test('a ui that is not an object is invalid', () {
      final resolution = resolveChatDataPart(_call({'ui': 'a card'}));

      expect(resolution.outcome, ChatDataPartOutcome.invalid);
      expect(resolution.type, 'unknown');
      expect(resolution.part, isNull);
    });

    test('an unknown type is invalid and named unknown', () {
      final resolution = resolveChatDataPart(
        _call({
          'ui': {'type': 'chart'},
        }),
      );

      expect(resolution.outcome, ChatDataPartOutcome.invalid);
      expect(resolution.type, 'unknown');
    });

    test('a known type with a broken field is invalid and keeps the type', () {
      final resolution = resolveChatDataPart(
        _call({
          'ui': {'type': 'table', 'columns': 'nope'},
        }),
      );

      expect(resolution.outcome, ChatDataPartOutcome.invalid);
      expect(resolution.type, 'table');
      expect(resolution.part, isNull);
    });

    test('a failed, cancelled or running call gets no part', () {
      const ui = {
        'ui': {'type': 'card', 'title': 'Build'},
      };
      for (final status in [
        ToolCallStatus.error,
        ToolCallStatus.cancelled,
        ToolCallStatus.running,
      ]) {
        final resolution = resolveChatDataPart(_call(ui, status: status));
        expect(resolution.part, isNull, reason: '$status');
        expect(resolution.outcome, isNull, reason: '$status');
      }
      expect(resolveChatDataPart(_call(ui, preparing: true)).outcome, isNull);
    });

    test('a completed call with a warning still gets its part', () {
      final resolution = resolveChatDataPart(
        _call({
          'ui': {'type': 'link', 'url': 'https://example.com'},
        }, status: ToolCallStatus.warning),
      );

      expect(resolution.outcome, ChatDataPartOutcome.rendered);
      expect(resolution.part, isA<ChatLinkPart>());
    });
  });
}
