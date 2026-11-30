import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/widgets/prompt_actions.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fake_chat_transport.dart';
import '../support/fake_hermes_server.dart';
import '../support/pump_chat.dart';

FakeHermesServer _server() {
  final server = FakeHermesServer()
    ..on(
      'GET',
      '/api/sessions',
      sessionListBody([
        sessionRow(id: 's1', title: 'Plan', lastActive: 1780000500),
      ]),
    )
    ..on(
      'GET',
      '/api/sessions/s1/messages',
      messageListBody('s1', [
        messageRow(id: 1, role: 'user', content: 'First prompt'),
        messageRow(id: 2, role: 'assistant', content: 'First answer'),
        messageRow(id: 3, role: 'user', content: 'Second prompt'),
        messageRow(id: 4, role: 'assistant', content: 'Second answer'),
      ]),
    );
  return server;
}

void main() {
  testWidgets('editing an earlier prompt asks first; Cancel sends no undo and '
      'Confirm undoes the turns and fills the composer', (tester) async {
    final server = _server();
    final transport = FakeChatTransport();
    await pumpChatScreen(tester, server: server, transport: transport);
    await openThread(tester, 'Plan');

    // The last prompt is edited from the reply bar; the earlier one carries
    // its own Edit.
    expect(find.bySemanticsLabel('Edit prompt'), findsNWidgets(2));
    final promptEdit = find.descendant(
      of: find.byType(PromptActions),
      matching: find.bySemanticsLabel('Edit prompt'),
    );
    await tester.ensureVisible(find.byType(PromptActions));
    await tester.tap(promptEdit);
    await tester.pumpAndSettle();

    expect(find.text('Edit this prompt?'), findsOneWidget);
    expect(
      find.text('1 later turn will be dropped. Files are not restored.'),
      findsOneWidget,
    );

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(transport.undos, isEmpty);
    expect(tester.widget<EditableText>(composerField).controller.text, isEmpty);

    await tester.tap(promptEdit);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit prompt'));
    await tester.pumpAndSettle();

    // The later turn and the chosen prompt's own turn.
    expect(transport.undos, hasLength(2));
    expect(transport.sends, isEmpty);
    expect(
      tester.widget<EditableText>(composerField).controller.text,
      'First prompt',
    );
  });
}
