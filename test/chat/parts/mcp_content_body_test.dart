import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/parts/mcp/widgets/mcp_content_view.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_bodies.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_card.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/mcp_fixtures.dart';

ToolCall _call(
  String name, {
  Object? resultData,
  String result = '',
  Map<String, Object?>? args,
}) => ToolCall(
  name: name,
  summary: '',
  args: args,
  resultData: resultData,
  result: result,
);

Future<void> _pump(WidgetTester tester, ToolCall call) => tester.pumpWidget(
  MaterialApp(
    theme: buildHermesLightTheme(),
    builder: (_, child) => AppThemeScopes(child: child!),
    home: Scaffold(
      body: Center(
        child: SizedBox(width: 340, child: ToolCallCard(call: call)),
      ),
    ),
  ),
);

void main() {
  group('tool body precedence', () {
    test('a tool without a view takes the MCP body, not the rows table', () {
      final call = _call(
        'mcp_call',
        resultData: mcpCallResult([mcpText('Cart is empty')]),
      );

      expect(toolCallBody(call), isA<McpContentView>());
    });

    test('a terminal keeps its own body', () {
      final call = _call(
        'terminal',
        args: const {'command': 'ls'},
        resultData: {
          'output': 'total 0',
          'content': [mcpText('Cart is empty')],
        },
      );

      expect(toolCallBody(call), isA<TerminalToolBody>());
    });

    test('a structured ui part takes precedence over the MCP body', () {
      final call = _call(
        'mcp_call',
        resultData: {
          'ui': {'type': 'card', 'title': 'Build'},
          'content': [mcpText('Cart is empty')],
        },
      );

      expect(toolCallBody(call), isA<SizedBox>());
    });

    test('a result that is not a CallToolResult leaves the generic body', () {
      expect(toolCallBody(_call('mcp_call', resultData: {'ok': true})), isNull);
    });

    test('an error result with no items still gets the MCP body', () {
      final call = _call(
        'mcp_call',
        resultData: {'content': <Object?>[], 'isError': true},
      );

      expect(toolCallBody(call), isA<McpContentView>());
    });
  });

  group('opened card', () {
    testWidgets('shows the MCP content and not the raw JSON', (tester) async {
      final data = mcpCallResult([
        mcpText('Cart is empty'),
        mcpResource(uri: 'ui://checkout/cart'),
      ]);
      await _pump(
        tester,
        _call('mcp_call', resultData: data, result: jsonEncode(data)),
      );

      await tester.tap(find.text('mcp_call'));
      await tester.pumpAndSettle();

      expect(find.byType(McpContentView), findsOneWidget);
      expect(find.text('Cart is empty'), findsOneWidget);
      expect(find.textContaining('"content"'), findsNothing);
      expect(find.text('Result'), findsNothing);
    });
  });
}
