import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:hermes_app/src/bot_screen/widgets/bot_screen_card.dart';
import 'package:hermes_app/src/chat/activity/widgets/activity_line.dart';
import 'package:hermes_app/src/chat/activity/bound_activity_panel.dart';
import 'package:hermes_app/src/chat/chat_transport.dart';
import 'package:hermes_app/src/chat/subagents/process_models.dart';
import 'package:hermes_app/src/windows/widgets/conversation_window_toolbar.dart';
import 'package:hermes_app/src/chat/gateway/hermes_gateway_transport.dart';
import 'package:hermes_app/src/chat/hermes_chat_repository.dart';
import 'package:hermes_app/src/chat/widgets/chat_branch_notice.dart';
import 'package:hermes_app/src/chat/widgets/chat_composer.dart';
import 'package:hermes_app/src/chat/widgets/chat_thread_view.dart';
import 'package:hermes_app/src/share/shared_item.dart';
import 'package:hermes_app/src/theme/app_icons.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/windows/conversation_window_args.dart';
import 'package:hermes_app/src/windows/conversation_window_screen.dart';
import 'package:hermes_app/src/windows/conversation_windows.dart'
    show kFindWindowCommand, kInspectorWindowCommand;
import 'package:hermes_app/src/windows/desktop_conversation_windows.dart';
import 'package:hermes_app/src/bot_screen/widgets/bot_screen_preview.dart';
import 'package:hermes_app/src/chat/widgets/process_output_card.dart';
import 'package:hermes_app/src/chat/widgets/following_chat_list.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_card.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';

import 'support/fake_chat_transport.dart';
import 'support/fake_gateway.dart';
import 'support/fake_hermes_server.dart';
import 'support/find_app_icon.dart';
import 'support/pump_chat.dart' show composerField;
import 'support/tooltip_finder.dart';

class _FakeLink implements ConversationWindowLink {
  final calls = <String>[];
  final titles = <String>[];
  final commandsIn = StreamController<String>.broadcast(sync: true);
  final keysIn = StreamController<bool>.broadcast(sync: true);

  void dispose() {
    commandsIn.close();
    keysIn.close();
  }

  @override
  Future<Map<String, String>> headers({Map<String, String>? rejected}) async =>
      const {};

  @override
  Stream<String> get commands => commandsIn.stream;

  @override
  Stream<bool> get keyChanges => keysIn.stream;

  @override
  void reportFocus(bool focused) => calls.add('focus:$focused');

  @override
  void reportThread(String title, {required bool pinned}) => titles.add(title);

  @override
  Future<void> showInMain(String threadId, String? profile) async =>
      calls.add('showInMain:$threadId:$profile');

  @override
  Future<void> showMain() async => calls.add('showMain');

  @override
  Future<void> present({
    required String frameName,
    required String title,
  }) async => calls.add('present:$title');

  @override
  Future<void> close() async => calls.add('close');

  @override
  Future<void> share(String text, Rect anchor) async =>
      calls.add('share:$text');
}

const _args = ConversationWindowArgs(
  threadId: 's1',
  profile: 'work',
  title: 'Trip plan',
  baseUrl: 'https://hermes.test',
  authRequired: true,
);

void main() {
  late FakeHermesServer server;
  late _FakeLink link;
  late FakeChatTransport transport;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    server = FakeHermesServer();
    link = _FakeLink();
    transport = FakeChatTransport();
    addTearDown(link.dispose);
    server
      ..on(
        'GET',
        '/api/sessions',
        sessionListBody([
          sessionRow(id: 's2', title: 'Other', lastActive: 1780000100),
          sessionRow(id: 's1', title: 'Trip plan'),
        ]),
      )
      ..on(
        'GET',
        '/api/sessions/s1/messages',
        messageListBody('s1', [
          messageRow(id: 1, role: 'user', content: 'Where to?'),
          messageRow(id: 2, role: 'assistant', content: 'Lisbon'),
        ]),
      );
  });

  Future<void> pump(
    WidgetTester tester, {
    ConversationDraft? draft,
    ChatTransport? withTransport,
    Widget Function(Widget app)? wrap,
  }) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final app = MaterialApp(
      builder: (_, child) => AppThemeScopes(child: child!),
      theme: buildHermesLightTheme(platform: TargetPlatform.macOS),
      home: ConversationWindowScreen(
        args: _args,
        draft: draft,
        link: link,
        chat: HermesChatRepository(server.client().raw),
        transport: withTransport ?? transport,
      ),
    );
    await tester.pumpWidget(wrap == null ? app : wrap(app));
    await tester.pumpAndSettle();
  }

  testWidgets('shows only its chat, on its own profile', (tester) async {
    await pump(tester);

    expect(find.text('Lisbon'), findsOneWidget);
    expect(find.text('Other'), findsNothing);
    expect(find.text('work'), findsOneWidget);
    expect(find.byKey(chatComposerFieldKey), findsOneWidget);
    final sessions = server.requestsTo('GET', '/api/sessions').single;
    expect(sessions.queryParameters['profile'], 'work');
    expect(link.calls, contains('present:Trip plan'));
  });

  testWidgets('offers no prompt library action', (tester) async {
    await pump(tester);

    // The library belongs to the main window's composer; a window has none.
    expect(find.byKey(const Key('composer-prompt-library')), findsNothing);
    expect(find.byKey(chatComposerFieldKey), findsOneWidget);
  });

  testWidgets('a branch shows no "Branched from" row, and so cannot navigate', (
    tester,
  ) async {
    server.on(
      'GET',
      '/api/sessions',
      sessionListBody([
        sessionRow(id: 's1', title: 'Trip plan')..['_branched_from'] = 's0',
      ]),
    );

    await pump(tester);

    expect(find.text('Lisbon'), findsOneWidget);
    expect(find.byType(ChatBranchNotice), findsNothing);
  });

  testWidgets('takes over the draft the main window handed it', (tester) async {
    await pump(
      tester,
      draft: const ConversationDraft(
        text: 'Half a thought',
        files: [SharedFile(path: '/tmp/a.txt', name: 'a.txt')],
      ),
    );

    expect(find.text('Half a thought'), findsOneWidget);
    expect(find.text('a.txt'), findsOneWidget);
  });

  testWidgets('sends on the profile it was opened from', (tester) async {
    await pump(tester);

    await tester.enterText(composerField, 'And then?');
    await tester.pump();
    await tester.tap(findAppIcon(AppIcons.sendArrow));
    await tester.pump();

    final send = transport.sends.single;
    expect(send.threadId, 's1');
    expect(send.profile, 'work');
    send.emit(const ReplyCompleted('Porto next'));
    await tester.pumpAndSettle();
  });

  testWidgets('threads its own choice receipts into the transcript', (
    tester,
  ) async {
    await pump(tester);

    final view = tester.widget<ChatThreadView>(find.byType(ChatThreadView));
    final receipts = view.partReceipts!;
    receipts.record('k', 'Retry');

    // A window shows one chat for its whole life; a rebuild keeps the receipt.
    link.keysIn.add(true);
    await tester.pumpAndSettle();
    expect(receipts.choiceFor('k'), 'Retry');
  });

  testWidgets('show in main window names the chat and its profile', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(find.tooltip('Show in Main Window'));

    expect(link.calls, contains('showInMain:s1:work'));
  });

  testWidgets('becoming key reads the chat again and tells the main window', (
    tester,
  ) async {
    await pump(tester);
    server.on('GET', '/api/sessions/s1', sessionRow(id: 's1', title: 'Porto'));

    link.keysIn.add(true);
    await tester.pumpAndSettle();

    expect(link.calls, contains('focus:true'));
    expect(find.text('Porto'), findsOneWidget);
    expect(link.titles, contains('Porto'));
  });

  testWidgets('the pin command pins the chat', (tester) async {
    await pump(tester);
    server.on(
      'PATCH',
      '/api/sessions/s1',
      sessionPatchBody(title: 'Trip plan', flags: {'pinned': true}),
    );

    link.commandsIn.add('pin');
    await tester.pumpAndSettle();

    expect(server.requestsTo('PATCH', '/api/sessions/s1'), hasLength(1));
    expect(find.tooltip('Unpin ⇧⌘P'), findsOneWidget);
  });

  testWidgets('the archive command archives the chat and closes the window', (
    tester,
  ) async {
    await pump(tester);
    server.on(
      'PATCH',
      '/api/sessions/s1',
      sessionPatchBody(title: 'Trip plan', flags: {'archived': true}),
    );

    link.commandsIn.add('archive');
    await tester.pumpAndSettle();

    expect(link.calls, contains('close'));
  });

  testWidgets('a deleted chat closes its window', (tester) async {
    await pump(tester);
    server.on('DELETE', '/api/sessions/s1', {'ok': true});

    await tester.tap(find.tooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();

    expect(server.requestsTo('DELETE', '/api/sessions/s1'), hasLength(1));
    expect(link.calls, contains('close'));
  });

  testWidgets('share hands the transcript to the share picker', (tester) async {
    await pump(tester);

    await tester.tap(find.tooltip('Share'));

    expect(
      link.calls,
      contains('share:## You\n\nWhere to?\n\n## Hermes\n\nLisbon'),
    );
  });

  testWidgets('the find command opens and closes the window\'s own Find, and '
      'gives the composer its focus back', (tester) async {
    await pump(tester);
    await tester.tap(composerField);
    await tester.pump();
    expect(
      tester.widget<EditableText>(composerField).focusNode.hasFocus,
      isTrue,
    );

    link.commandsIn.add(kFindWindowCommand);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('conversation-find-field')), findsOneWidget);
    expect(
      tester.widget<EditableText>(composerField).focusNode.hasFocus,
      isFalse,
    );

    link.commandsIn.add(kFindWindowCommand);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('conversation-find-field')), findsNothing);
    expect(
      tester.widget<EditableText>(composerField).focusNode.hasFocus,
      isTrue,
    );
  });

  testWidgets('closing Find brings the caret back even from a node outside '
      'the panel', (tester) async {
    final elsewhere = FocusNode(debugLabel: 'elsewhere');
    addTearDown(elsewhere.dispose);
    await pump(
      tester,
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
    await tester.tap(composerField);
    await tester.pump();
    link.commandsIn.add(kFindWindowCommand);
    await tester.pumpAndSettle();
    expect(
      tester.widget<EditableText>(composerField).focusNode.hasFocus,
      isFalse,
    );

    elsewhere.requestFocus();
    await tester.pump();
    link.commandsIn.add(kFindWindowCommand);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('conversation-find-field')), findsNothing);
    expect(
      tester.widget<EditableText>(composerField).focusNode.hasFocus,
      isTrue,
    );
  });

  testWidgets('the Activity panel of a window shows no Bot screen card and '
      'requests no frames', (tester) async {
    final gateway = FakeGateway()..activeSessions = {};
    gateway.handlers['display.status'] = (_) => {
      'supported': true,
      'installed': true,
      'running': true,
      'lease': {'holder': 'agent'},
    };
    final gatewayTransport = HermesGatewayTransport(connect: gateway.connect);
    addTearDown(gatewayTransport.close);
    await pump(tester, withTransport: gatewayTransport);

    link.commandsIn.add(kInspectorWindowCommand);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 12));

    expect(find.byKey(const Key('activity-panel')), findsOneWidget);
    expect(find.byType(BotScreenCard), findsNothing);
    expect(gateway.methods.where((m) => m.startsWith('display.')), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(gatewayTransport.close);
  });

  testWidgets('a window\'s program cards show what frames said, offer no '
      'Stop and read or stop nothing', (tester) async {
    final gateway = FakeGateway()..activeSessions = {};
    gateway.handlers['session.resume'] = (params) => {
      'session_id': 'rt-1',
      'stored_session_id': params['session_id'],
      'session_key': params['session_id'],
    };
    // Invented: a program Hermes would list as running.
    gateway.handlers['process.list'] = (_) => {
      'processes': [
        {
          'session_id': 'proc_dev',
          'command': 'npm run dev',
          'status': 'running',
        },
      ],
    };
    gateway.handlers['process.kill'] = (_) => {'status': 'killed'};
    final gatewayTransport = HermesGatewayTransport(connect: gateway.connect);
    addTearDown(gatewayTransport.close);
    await pump(tester, withTransport: gatewayTransport);

    await tester.enterText(composerField, 'Start the dev server');
    await tester.pump();
    await tester.tap(find.tooltip('Send'));
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
    gateway.event('agent.terminal.output', gateway.lastSessionId, {
      'process_id': 'proc_dev',
      'chunk': 'ready on :5173\n',
    });
    link.commandsIn.add(kInspectorWindowCommand);
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
    await tester.pump(const Duration(seconds: 12));
    final card = find.byType(ProcessOutputCard);
    expect(card, findsOneWidget, reason: 'the frame made a card');
    expect(find.text('Process proc_dev · Output received'), findsOneWidget);
    expect(
      gateway.methods.where((m) => m.startsWith('process.')),
      isEmpty,
      reason: 'the window reads no program list by itself',
    );

    // Even once the list has named the program as running (as a writable
    // panel's read would have), the window offers no Stop.
    final windowChat = tester
        .widget<BoundActivityPanel>(find.byType(BoundActivityPanel))
        .chat;
    final binding = gatewayTransport.ownedSessionFor(
      's1',
      profile: windowChat.profile,
    )!;
    windowChat
        .processOutputsIn(windowChat.selectedThread!)!
        .applyList(
          parseProcessList({
            'processes': [
              {
                'session_id': 'proc_dev',
                'command': 'npm run dev',
                'status': 'running',
              },
            ],
          })!,
          attachment: binding,
        );
    gateway.event('agent.terminal.output', gateway.lastSessionId, {
      'process_id': 'proc_dev',
      'chunk': 'compiled\n',
    });
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
    expect(find.text('npm run dev'), findsOneWidget, reason: 'named');
    expect(find.textContaining('Running'), findsOneWidget);
    await tester.tap(card);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      tester.widget<ProcessOutputCard>(card).onStop,
      isNull,
      reason: 'no Stop in a window',
    );
    expect(find.text('Stop program'), findsNothing);
    final lists = gateway.methods.where((m) => m == 'process.list').length;
    await tester.pump(const Duration(seconds: 12));
    expect(gateway.methods.where((m) => m == 'process.list'), hasLength(lists));
    expect(gateway.methods, isNot(contains('process.kill')));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(gatewayTransport.close);
  });

  testWidgets('a computer_use call in a window shows no Bot screen preview '
      'and requests no frames', (tester) async {
    final gateway = FakeGateway()..activeSessions = {};
    gateway.handlers['display.status'] = (_) => {
      'supported': true,
      'installed': true,
      'running': true,
      'lease': {'holder': 'agent'},
    };
    gateway.handlers['session.resume'] = (params) => {
      'session_id': 'rt-1',
      'stored_session_id': params['session_id'],
      'session_key': params['session_id'],
    };
    final gatewayTransport = HermesGatewayTransport(connect: gateway.connect);
    addTearDown(gatewayTransport.close);
    await pump(tester, withTransport: gatewayTransport);

    await tester.enterText(composerField, 'Book a table');
    await tester.pump();
    await tester.tap(find.tooltip('Send'));
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
    gateway
      ..event('message.start', gateway.lastSessionId)
      ..event('tool.start', gateway.lastSessionId, {
        'tool_id': 'c1',
        'name': 'computer_use',
        'context': 'click',
      });
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump();
    }
    await tester.pump(const Duration(seconds: 12));

    expect(find.byType(ToolCallCard), findsOneWidget);
    expect(find.byType(BotScreenPreview), findsNothing);
    expect(gateway.methods.where((m) => m.startsWith('display.')), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(gatewayTransport.close);
  });

  testWidgets('a tool call the reader opened stays open when the list is '
      'built anew', (tester) async {
    await pump(tester);
    await tester.enterText(composerField, 'Hello');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    final send = transport.sends.last;
    send
      ..emit(const ReplyStarted())
      ..emit(const ToolStarted(id: 't1', name: 'tool1', summary: 's', args: {}))
      ..emit(const ToolFinished(id: 't1', name: 'tool1', result: 'RESULT-w'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byType(ToolCallCard));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('RESULT-w'), findsOneWidget);

    (tester.state(find.byType(FollowingChatList)) as dynamic).recoverForTest();
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }

    expect(find.textContaining('RESULT-w'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('shows the requests of its own chat only, and marks the '
      'inspector button', (tester) async {
    await pump(tester);
    expect(find.byKey(const Key('needs-you-dock')), findsNothing);

    await tester.enterText(composerField, 'Hello');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    final send = transport.sends.last;
    send
      ..emit(const ReplyStarted())
      ..emit(const SessionReclaimed('rt-1', 's1', 'Opened elsewhere'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const Key('needs-you-dock')), findsOneWidget);
    expect(find.text('Session opened elsewhere'), findsOneWidget);
    expect(find.text('1 of 2'), findsNothing);
    expect(find.bySemanticsLabel('Show Inspector, 1 needs you'), findsOne);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the toolbar subtitle carries this window\'s own working '
      'sentence, and no line is drawn', (tester) async {
    final otherLink = _FakeLink();
    final otherTransport = FakeChatTransport();
    addTearDown(otherLink.dispose);
    tester.view.physicalSize = const Size(1800, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    Widget window(_FakeLink link, FakeChatTransport transport) => Expanded(
      child: ConversationWindowScreen(
        args: _args,
        link: link,
        chat: HermesChatRepository(server.client().raw),
        transport: transport,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => AppThemeScopes(child: child!),
        theme: buildHermesLightTheme(platform: TargetPlatform.macOS),
        home: Row(
          children: [
            window(link, transport),
            window(otherLink, otherTransport),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final status = find.byKey(const Key('mac-subtitle-status'));
    expect(status, findsNothing);

    await tester.enterText(composerField.first, 'Hello');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    transport.sends.last
      ..emit(const ReplyStarted())
      ..emit(
        const SessionWaitUpdated(
          'process',
          'Waiting for background process',
          runtimeId: 'rt-1',
        ),
      );
    await tester.pump(const Duration(milliseconds: 300));

    expect(status, findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(ConversationWindowToolbar).first,
        matching: find.text('Waiting for background process'),
      ),
      findsOneWidget,
    );
    expect(find.byType(ActivityLine), findsNothing);

    transport.sends.last.emit(
      const SessionWaitUpdated('process', '', runtimeId: 'rt-1'),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(status, findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
