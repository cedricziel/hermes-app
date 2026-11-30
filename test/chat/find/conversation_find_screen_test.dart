import 'package:flutter/services.dart';
import 'package:flutter_chat_ui/flutter_chat_ui.dart' show ChatAnimatedList;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_transport.dart';
import 'package:hermes_app/src/chat/find/widgets/conversation_find_panel.dart';
import 'package:hermes_app/src/chat/widgets/following_chat_list.dart';
import 'package:hermes_app/src/chat/widgets/thread_sidebar.dart';
import 'package:hermes_app/src/workspaces/hermes_workspaces_repository.dart';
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
        sessionListBody([
          // A folder, so the phone header draws its folder row at a large text
          // size, as the app's own screens do.
          sessionRow(id: 'stored', title: 'Synthetic')
            ..['cwd'] = '/Users/me/notes',
          sessionRow(id: 'other', title: 'Elsewhere'),
          sessionRow(id: 'deep', title: 'Deep history'),
          sessionRow(id: 'broken', title: 'Broken history'),
        ]),
      )
      ..on(
        'GET',
        '/api/sessions/other/messages',
        messageListBody('other', [
          messageRow(id: 1, role: 'user', content: 'Another chat entirely'),
        ]),
      )
      // 100 rows is one full page, so the repository reports more behind it.
      ..on(
        'GET',
        '/api/sessions/deep/messages',
        messageListBody('deep', [
          for (var i = 1; i <= 100; i++)
            messageRow(
              id: i,
              role: i.isEven ? 'user' : 'assistant',
              content: 'Deep line $i.',
            ),
        ]),
      )
      ..on('GET', '/api/sessions/broken/messages', {
        'detail': 'boom',
      }, status: 500)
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

  HermesWorkspacesRepository workspaceRepository(FakeHermesServer server) =>
      HermesWorkspacesRepository(
        server.client().raw,
        (method, params, {required timeout}) async => {
          'cwd': '/Users/me/notes',
        },
      );

  Finder findField() => find.byKey(const Key('conversation-find-field'));

  Finder transcriptScrollable() => find.descendant(
    of: find.byType(ChatAnimatedList),
    matching: find.byType(Scrollable),
  );

  double offset(WidgetTester tester) =>
      tester.state<ScrollableState>(transcriptScrollable()).position.pixels;

  double maxOffset(WidgetTester tester) => tester
      .state<ScrollableState>(transcriptScrollable())
      .position
      .maxScrollExtent;

  /// Pumps frames without waiting for the chat to settle: a pending reply's
  /// indicator animates forever, and the jump's animation needs frames.
  Future<void> frames(WidgetTester tester, [int count = 10]) async {
    for (var i = 0; i < count; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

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

  testWidgets('Escape closes Find and gives the composer its focus back', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(composerField);
    await tester.enterText(composerField, 'a draft stays');
    await tester.pump();
    expect(
      tester.widget<EditableText>(composerField).focusNode.hasFocus,
      isTrue,
    );

    commands.invoke(MacCommand.findInConversation);
    await tester.pumpAndSettle();
    expect(findField(), findsOneWidget);
    expect(
      tester.widget<EditableText>(composerField).focusNode.hasFocus,
      isFalse,
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(findField(), findsNothing);
    expect(
      tester.widget<EditableText>(composerField).controller.text,
      'a draft stays',
    );
    expect(
      tester.widget<EditableText>(composerField).focusNode.hasFocus,
      isTrue,
    );
  });

  testWidgets('closing brings the caret back even from a node outside the '
      'panel', (tester) async {
    final elsewhere = FocusNode(debugLabel: 'elsewhere');
    addTearDown(elsewhere.dispose);
    await pumpChatScreen(
      tester,
      server: server,
      commands: commands,
      wrap: (app) => Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          children: [
            app,
            Positioned(
              left: 0,
              top: 0,
              width: 1,
              height: 1,
              child: Focus(
                focusNode: elsewhere,
                child: const SizedBox.shrink(),
              ),
            ),
          ],
        ),
      ),
    );
    await openThread(tester, 'Synthetic');
    await tester.tap(composerField);
    await tester.pump();
    commands.invoke(MacCommand.findInConversation);
    await tester.pumpAndSettle();
    expect(
      tester.widget<EditableText>(composerField).focusNode.hasFocus,
      isFalse,
    );

    // A node the panel does not own: nothing the panel unmounts can hand the
    // focus back, so only the panel's own restore can.
    elsewhere.requestFocus();
    await tester.pump();
    await tester.tap(find.byKey(const Key('conversation-find-close')));
    await tester.pumpAndSettle();

    expect(findField(), findsNothing);
    expect(
      tester.widget<EditableText>(composerField).focusNode.hasFocus,
      isTrue,
    );
  });

  testWidgets('switching chats closes Find', (tester) async {
    await open(tester);
    commands.invoke(MacCommand.findInConversation);
    await tester.pumpAndSettle();
    expect(findField(), findsOneWidget);

    await openThread(tester, 'Elsewhere');
    await tester.pumpAndSettle();

    expect(findField(), findsNothing);
  });

  testWidgets('says older messages are not searched when a page is held back', (
    tester,
  ) async {
    await pumpChatScreen(tester, server: server, commands: commands);
    await openThread(tester, 'Deep history');

    commands.invoke(MacCommand.findInConversation);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const Key('conversation-find-older-note')),
      findsOneWidget,
    );
  });

  testWidgets('says there is nothing to search when the chat did not load', (
    tester,
  ) async {
    await pumpChatScreen(tester, server: server, commands: commands);
    await openThread(tester, 'Broken history');

    commands.invoke(MacCommand.findInConversation);
    await tester.pumpAndSettle();
    await tester.enterText(findField(), 'anything');
    await tester.pump();

    expect(
      find.text(
        "This chat's messages aren't loaded yet, so there is nothing to search.",
      ),
      findsOneWidget,
    );
  });

  testWidgets('a reply that grows after a jump does not pull the reader down', (
    tester,
  ) async {
    final transport = FakeChatTransport();
    await pumpChatScreen(
      tester,
      server: server,
      commands: commands,
      transport: transport,
    );
    await openThread(tester, 'Synthetic');
    await tester.enterText(composerField, 'go');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward));
    await tester.pump();
    final send = transport.sends.single..emit(const ReplyStarted());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    commands.invoke(MacCommand.findInConversation);
    await frames(tester);
    await tester.enterText(findField(), 'lantern keeper');
    await tester.pump();
    expect(find.text('1 match'), findsOneWidget);
    final list =
        tester.state(find.byType(FollowingChatList)) as FollowingChatListHooks;
    expect(list.followingForTest, isTrue);

    await tester.tap(find.byKey(const ValueKey('conversation-find-hit-0')));
    // Picking a hit stops the list following at once, before its scroll
    // notifications arrive: a growing reply must not carry the reader back.
    expect(list.followingForTest, isFalse);
    await frames(tester, 30);
    final jumped = offset(tester);
    expect(jumped, lessThan(maxOffset(tester)), reason: 'the jump moved');
    final grewFrom = maxOffset(tester);
    expect(jumped, lessThan(grewFrom - 50));

    send.emit(
      const ReplyDelta(
        ' and then a tail that keeps growing after the jump, with enough '
        'words to make the transcript taller than it was when the reader '
        'picked the old message.',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(maxOffset(tester), greaterThan(grewFrom));
    expect(offset(tester), lessThan(jumped + 30));
    expect(offset(tester), lessThan(maxOffset(tester) - 200));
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

  for (final (size, inset, scale, platform) in const [
    (Size(375, 667), 300.0, 1.0, TargetPlatform.iOS),
    (Size(320, 568), 300.0, 1.0, TargetPlatform.iOS),
    // Material chrome moves the title below the bar at a large text size,
    // which makes the bar taller still.
    (Size(320, 568), 260.0, 2.0, TargetPlatform.android),
  ]) {
    testWidgets('fits ${size.width.toInt()}x${size.height.toInt()} at '
        '${scale}x with the keyboard up', (tester) async {
      await pumpChatScreen(
        tester,
        server: server,
        commands: commands,
        platform: platform,
        size: size,
        // At a large text size the folder line leaves the bar for a
        // full-width row under it, as it does in the app, which has a
        // workspaces repository; at 1x that line stays in the bar.
        workspaces: scale >= 1.3 ? workspaceRepository(server) : null,
        wrap: (app) => MediaQuery(
          data: MediaQueryData(
            size: size,
            padding: const EdgeInsets.only(top: 24),
            viewInsets: EdgeInsets.only(bottom: inset),
            textScaler: TextScaler.linear(scale),
          ),
          child: app,
        ),
      );
      // At a large text size the first row sits below the fold of the chat
      // list, where the lazy list has not built it yet.
      final row = find.descendant(
        of: find.byType(ThreadSidebar),
        matching: find.text('Synthetic'),
      );
      if (row.evaluate().isEmpty) {
        await tester.drag(find.byType(ListView), const Offset(0, -240));
        await tester.pumpAndSettle();
      }
      await openThread(tester, 'Synthetic');

      commands.invoke(MacCommand.findInConversation);
      await tester.pumpAndSettle();
      // Enough matches to reach the panel's own cap on the results list.
      await tester.enterText(findField(), 'line');
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(findField(), findsOneWidget);
      expect(find.text('39 matches'), findsOneWidget);
      final panel = tester.getRect(find.byType(ConversationFindPanel));
      expect(panel.top, greaterThanOrEqualTo(0));
      expect(
        panel.bottom,
        lessThanOrEqualTo(size.height - inset),
        reason: 'the panel stays above the keyboard',
      );
    });
  }

  testWidgets('fits a 3x landscape phone with the keyboard up', (tester) async {
    // The largest accessibility text size on an iPhone in landscape, with the
    // keyboard up. The chat list is opened at a roomier size first, because at
    // 3x text its only row sits below the chat list's fold.
    final media = ValueNotifier(
      const MediaQueryData(
        size: Size(667, 900),
        padding: EdgeInsets.only(top: 24),
        textScaler: TextScaler.linear(3),
      ),
    );
    addTearDown(media.dispose);
    await pumpChatScreen(
      tester,
      server: server,
      commands: commands,
      platform: TargetPlatform.iOS,
      size: const Size(667, 900),
      workspaces: workspaceRepository(server),
      wrap: (app) => ValueListenableBuilder<MediaQueryData>(
        valueListenable: media,
        builder: (_, data, child) => MediaQuery(data: data, child: child!),
        child: app,
      ),
    );
    await openThread(tester, 'Synthetic');

    media.value = const MediaQueryData(
      size: Size(667, 375),
      padding: EdgeInsets.only(top: 24),
      viewInsets: EdgeInsets.only(bottom: 202),
      textScaler: TextScaler.linear(3),
    );
    tester.view.physicalSize = const Size(667, 375);
    await tester.pumpAndSettle();

    commands.invoke(MacCommand.findInConversation);
    await tester.pumpAndSettle();
    await tester.enterText(findField(), 'line');
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(findField(), findsOneWidget);
    final panel = tester.getRect(find.byType(ConversationFindPanel));
    expect(
      panel.bottom,
      lessThanOrEqualTo(375 - 202),
      reason: 'the panel stays above the keyboard',
    );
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
