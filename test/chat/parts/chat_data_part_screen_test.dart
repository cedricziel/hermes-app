import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_transport.dart';

import '../../support/fake_chat_transport.dart';
import '../../support/fake_hermes_server.dart';
import '../../support/pump_chat.dart';

const _options = {
  'type': 'options',
  'prompt': 'Retry the build?',
  'options': [
    {'id': 'retry', 'label': 'Retry'},
    {'id': 'skip', 'label': 'Skip'},
  ],
};

/// Pumps a chat, sends one prompt and finishes its turn with a tool call that
/// returns the options part, leaving the part in the transcript.
Future<FakeChatTransport> _openOptions(WidgetTester tester) async {
  final server = FakeHermesServer()
    ..on('GET', '/api/sessions', sessionListBody(const []));
  final transport = FakeChatTransport();
  await pumpChatScreen(tester, server: server, transport: transport);
  await tester.enterText(composerField, 'render the build');
  await tester.pump();
  await tester.tap(find.byIcon(Icons.arrow_upward));
  await tester.pump();
  final turn = transport.sends.single;
  turn.emit(const ToolStarted(id: 't1', name: 'plugin_render', summary: ''));
  turn.emit(
    ToolFinished(
      id: 't1',
      name: 'plugin_render',
      resultData: {'ui': _options},
      result: jsonEncode({'ui': _options}),
    ),
  );
  turn.emit(const ReplyCompleted('Done.'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  return transport;
}

Future<void> _settleSend(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets(
    'one tap sends one prompt, leaves a receipt and keeps the draft',
    (tester) async {
      final transport = await _openOptions(tester);

      await tester.enterText(composerField, 'Retry');
      await tester.pump();
      await tester.tap(find.widgetWithText(OutlinedButton, 'Retry'));
      await _settleSend(tester);

      expect(transport.sends, hasLength(2));
      expect(transport.sends.last.text, 'Retry');
      expect(find.text('Sent'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Retry'), findsNothing);
      expect(
        tester.widget<EditableText>(composerField).controller.text,
        'Retry',
        reason: 'the part did not send the composer draft',
      );
    },
  );

  testWidgets('a second tap after acceptance sends nothing', (tester) async {
    final transport = await _openOptions(tester);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Retry'));
    await _settleSend(tester);
    expect(transport.sends, hasLength(2));

    // A live control again would send a second prompt; a receipt does not.
    final again = find.widgetWithText(OutlinedButton, 'Retry');
    if (again.evaluate().isNotEmpty) {
      await tester.tap(again);
      await _settleSend(tester);
      // The first choice's turn is still running. Finish it, so a second
      // choice that was queued would go out and show up as a third send.
      transport.sends.last.emit(const ReplyCompleted('Done.'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    expect(transport.sends, hasLength(2));
    expect(find.text('Sent'), findsOneWidget);
  });
}
