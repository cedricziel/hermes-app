import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_transport.dart';
import 'package:hermes_app/src/chat/parts/mcp/widgets/mcp_content_view.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/fake_chat_transport.dart';
import '../../support/fake_hermes_server.dart';
import '../../support/mcp_fixtures.dart';
import '../../support/pump_chat.dart';

/// Pumps a chat, sends one prompt and finishes its turn with a tool call that
/// returns an MCP CallToolResult.
Future<FakeChatTransport> _openMcpResult(WidgetTester tester) async {
  final server = FakeHermesServer()
    ..on('GET', '/api/sessions', sessionListBody(const []));
  final transport = FakeChatTransport();
  await pumpChatScreen(tester, server: server, transport: transport);
  await tester.enterText(composerField, 'look in the cart');
  await tester.pump();
  await tester.tap(find.byIcon(Icons.arrow_upward));
  await tester.pump();
  final data = mcpCallResult([
    mcpText('The cart is empty.'),
    mcpResource(uri: 'ui://checkout/cart'),
  ]);
  final turn = transport.sends.single;
  turn.emit(const ToolStarted(id: 't1', name: 'mcp_call', summary: ''));
  turn.emit(
    ToolFinished(
      id: 't1',
      name: 'mcp_call',
      resultData: data,
      result: jsonEncode(data),
    ),
  );
  turn.emit(const ReplyCompleted('Done.'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  return transport;
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('an MCP tool result draws its content instead of raw JSON', (
    tester,
  ) async {
    await _openMcpResult(tester);

    await tester.tap(find.text('mcp_call'));
    await tester.pumpAndSettle();

    expect(find.byType(McpContentView), findsOneWidget);
    expect(find.text('The cart is empty.'), findsOneWidget);
    expect(find.text('ui://checkout/cart'), findsOneWidget);
    expect(find.textContaining('"content"'), findsNothing);
  });
}
