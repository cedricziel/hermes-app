import 'package:flutter/services.dart';
import 'package:flutter_chat_ui/flutter_chat_ui.dart' show ChatAnimatedList;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/widgets/thread_sidebar.dart';
import 'package:hermes_app/src/macos/mac_commands.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_chat_transport.dart';
import '../../support/fake_hermes_server.dart';
import '../../support/pump_chat.dart';

/// Find in Conversation through the real chat screen: the menu command, the
/// phone header action, Escape, the jump into the transcript, and the promise
/// that none of it asks the server anything.
void main() {
  late FakeHermesServer server;
  late MacCommandRegistry commands;

  const targetPhrase = 'the lantern keeper';

  setUp(() {
    commands = MacCommandRegistry();
    server = FakeHermesServer()
      ..on(
        'GET',
        '/api/sessions',
        sessionListBody([sessionRow(id: 'stored', title: 'Synthetic')]),
      )
      ..on(
        'GET',
        '/api/sessions/stored/messages',
        messageListBody('stored', [
          messageRow(
            id: 1,
            role: 'user',
            content: 'Where is $targetPhrase? ${'Filler words. ' * 40}',
          ),
          for (var i = 2; i <= 40; i++)
            messageRow(
              id: i,
              role: i.isEven ? 'assistant' : 'user',
              content: 'Line $i. ${'More words. ' * 40}',
            ),
        ]),
      );
  });

  Finder findField() => find.byKey(const Key('conversation-find-field'));

  Finder transcriptScrollable() => find.descendant(
    of: find.byType(ChatAnimatedList),
    matching: find.byType(Scrollable),
  );

  double offset(WidgetTester tester) =>
      tester.state<ScrollableState>(transcriptScrollable()).position.pixels;

  Future<void> open(WidgetTester tester) async {
    await pumpChatScreen(tester, server: server, commands: commands);
    await openThread(tester, 'Synthetic');
  }

  testWidgets('the menu command opens and closes Find in the open chat', (
    tester,
  ) async {
    await open(tester);
    expect(commands.handlerFor(MacCommand.findInConversation)?.enabled, isTrue);

    expect(commands.invoke(MacCommand.findInConversation), isTrue);
    await tester.pumpAndSettle();
    expect(findField(), findsOneWidget);

    expect(commands.invoke(MacCommand.findInConversation), isTrue);
    await tester.pumpAndSettle();
    expect(findField(), findsNothing);
  });

  testWidgets('the command is off without an open chat', (tester) async {
    await pumpChatScreen(tester, server: server, commands: commands);
    expect(
      commands.handlerFor(MacCommand.findInConversation)?.enabled,
      isFalse,
    );
  });

  testWidgets('Command-F still opens the cross-chat search', (tester) async {
    await open(tester);
    commands.invoke(MacCommand.findInConversation);
    await tester.pumpAndSettle();

    commands.invoke(MacCommand.find);
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(ThreadSidebar),
        matching: find.byKey(const Key('thread-search-field')),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the phone header action opens Find', (tester) async {
    await pumpChatScreen(
      tester,
      server: server,
      commands: commands,
      platform: TargetPlatform.iOS,
      size: const Size(390, 844),
    );
    await openThread(tester, 'Synthetic');

    await tester.tap(find.byKey(const Key('header-find')));
    await tester.pumpAndSettle();
    expect(findField(), findsOneWidget);
  });

  testWidgets('Escape closes Find and leaves the composer as it was', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(composerField, 'a draft stays');
    await tester.pump();

    commands.invoke(MacCommand.findInConversation);
    await tester.pumpAndSettle();
    expect(findField(), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(findField(), findsNothing);
    expect(
      tester.widget<EditableText>(composerField).controller.text,
      'a draft stays',
    );
  });

  testWidgets('picking a match scrolls the transcript to that message', (
    tester,
  ) async {
    await open(tester);
    Finder inTranscript() => find.descendant(
      of: find.byType(ChatAnimatedList),
      matching: find.textContaining(targetPhrase, findRichText: true),
    );
    final bottom = offset(tester);
    expect(inTranscript(), findsNothing);

    commands.invoke(MacCommand.findInConversation);
    await tester.pumpAndSettle();
    await tester.enterText(findField(), 'lantern keeper');
    await tester.pump();
    expect(find.text('1 match'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('conversation-find-hit-0')));
    await tester.pumpAndSettle();

    expect(offset(tester), lessThan(bottom));
    expect(inTranscript(), findsOneWidget);
  });

  testWidgets('the composer still sends while Find is open', (tester) async {
    final transport = FakeChatTransport();
    await pumpChatScreen(
      tester,
      server: server,
      commands: commands,
      transport: transport,
    );
    await openThread(tester, 'Synthetic');

    commands.invoke(MacCommand.findInConversation);
    await tester.pumpAndSettle();
    await tester.enterText(composerField, 'still typing');
    await tester.pump();
    expect(
      tester.widget<EditableText>(composerField).controller.text,
      'still typing',
    );

    await tester.tap(find.byIcon(Icons.arrow_upward));
    await tester.pump();

    expect(transport.sends, hasLength(1));
    expect(findField(), findsOneWidget);
  });

  testWidgets('find sends nothing and asks for no history', (tester) async {
    await open(tester);
    final before = server.requests.length;

    commands.invoke(MacCommand.findInConversation);
    await tester.pumpAndSettle();
    await tester.enterText(findField(), 'Line 3');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('conversation-find-hit-0')));
    await tester.pumpAndSettle();
    await tester.enterText(findField(), 'zzz nothing');
    await tester.pump();

    expect(server.requests.length, before);
  });
}
