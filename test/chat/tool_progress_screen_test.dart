import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_transport.dart';
import 'package:hermes_app/src/chat/tool_progress.dart';

import '../support/fake_chat_transport.dart';
import '../support/pump_chat.dart';

void main() {
  testWidgets('a running call draws its latest progress on the chat screen, '
      'and lets it go when the call ends', (tester) async {
    final transport = FakeChatTransport();
    await pumpChatScreen(tester, transport: transport);
    await tester.enterText(composerField, 'index the repository');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward));
    await tester.pump();

    final send = transport.sends.single;
    send
      ..emit(const ThreadBound('stored'))
      ..emit(const ReplyStarted())
      ..emit(
        const ToolStarted(
          id: 'call-1',
          name: 'index_repository',
          runtimeId: 'runtime',
        ),
      );
    await tester.pump();

    // A burst the throttled gateway could send over a long call: the card
    // keeps up and ends on the newest report, without an exception.
    for (var i = 0; i <= 100; i++) {
      send.emit(
        ToolProgressUpdated(
          toolId: 'call-1',
          progress: ToolProgress(
            progress: i.toDouble(),
            total: 100,
            percent: i,
            message: 'Indexing file $i of 100',
          ),
          runtimeId: 'runtime',
        ),
      );
    }
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('100%'), findsOneWidget);
    expect(find.text('Indexing file 100 of 100'), findsOneWidget);
    expect(find.text('0%'), findsNothing);

    send.emit(const ToolFinished(id: 'call-1', name: 'index_repository'));
    await tester.pump();

    expect(find.text('Indexing file 100 of 100'), findsNothing);
    expect(find.textContaining('Indexing file'), findsNothing);

    send.emit(const ReplyCompleted('Indexed 100 files.'));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a percent-less report draws its line without a percentage', (
    tester,
  ) async {
    final transport = FakeChatTransport();
    await pumpChatScreen(tester, transport: transport);
    await tester.enterText(composerField, 'index the repository');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward));
    await tester.pump();

    final send = transport.sends.single;
    send
      ..emit(const ThreadBound('stored'))
      ..emit(const ReplyStarted())
      ..emit(
        const ToolStarted(
          id: 'call-1',
          name: 'index_repository',
          runtimeId: 'runtime',
        ),
      )
      ..emit(
        const ToolProgressUpdated(
          toolId: 'call-1',
          progress: ToolProgress(
            progress: 3,
            total: 12,
            message: 'Reading lib/src/chat',
          ),
          runtimeId: 'runtime',
        ),
      );
    await tester.pump();

    expect(find.text('Reading lib/src/chat'), findsOneWidget);
    expect(find.textContaining('%'), findsNothing);

    send.emit(const ReplyCompleted('Read 12 files.'));
    await tester.pump(const Duration(seconds: 1));
  });
}
