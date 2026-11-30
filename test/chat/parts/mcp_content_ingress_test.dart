import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/parts/mcp/mcp_content.dart';
import 'package:hermes_app/src/chat/parts/mcp/mcp_content_ingress.dart';

import '../../support/mcp_fixtures.dart';

ToolCall _call(
  Object? resultData, {
  String name = 'mcp_call',
  ToolCallStatus status = ToolCallStatus.completed,
  String result = '',
  bool preparing = false,
}) => ToolCall(
  name: name,
  summary: '',
  resultData: resultData,
  status: status,
  result: result,
  preparing: preparing,
);

void main() {
  group('resolveMcpContent', () {
    test('reads a CallToolResult from a completed call', () {
      final result = resolveMcpContent(_call(mcpCallResult([mcpText('Done')])));

      expect((result!.items.single as McpTextItem).text, 'Done');
    });

    test('reads a result that arrived as JSON text', () {
      final result = resolveMcpContent(
        _call(null, result: jsonEncode(mcpCallResult([mcpText('Done')]))),
      );

      expect((result!.items.single as McpTextItem).text, 'Done');
    });

    test('a tool result that is not a CallToolResult resolves nothing', () {
      for (final data in <Object?>[
        {'ok': true},
        'plain text',
        null,
        [1, 2, 3],
        {'content': 'text'},
      ]) {
        expect(resolveMcpContent(_call(data)), isNull, reason: '$data');
      }
    });

    test('a failed, cancelled or running call reads nothing', () {
      final data = mcpCallResult([mcpText('Done')]);
      for (final status in [
        ToolCallStatus.error,
        ToolCallStatus.cancelled,
        ToolCallStatus.running,
      ]) {
        expect(resolveMcpContent(_call(data, status: status)), isNull);
      }
      expect(resolveMcpContent(_call(data, preparing: true)), isNull);
    });

    test('a warning result still reads its content', () {
      final result = resolveMcpContent(
        _call(
          mcpCallResult([mcpText('Partly done')]),
          status: ToolCallStatus.warning,
        ),
      );

      expect(result, isNotNull);
    });

    test('a deep payload keeps its failed parse instead of retrying', () {
      final deep = '${'[' * 40000}0${']' * 40000}';
      final call = _call(
        mcpCallResult([mcpResource(mimeType: 'application/json', text: deep)]),
      );

      final first = resolveMcpContent(call);
      final second = resolveMcpContent(call);

      expect(first, isNotNull);
      expect(identical(first, second), isTrue);
    });

    test('the parse is kept for the same call object', () {
      final call = _call(mcpCallResult([mcpText('Done')]));

      expect(
        identical(resolveMcpContent(call), resolveMcpContent(call)),
        isTrue,
      );
    });
  });
}
