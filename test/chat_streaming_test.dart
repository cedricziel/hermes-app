import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_chat_core/flutter_chat_core.dart' show TextMessage;
import 'package:flutter_chat_ui/flutter_chat_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/auth/auth_controller.dart';
import 'package:hermes_app/src/chat/chat_message_kinds.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/chat_screen.dart';
import 'package:hermes_app/src/chat/chat_transport.dart';
import 'package:hermes_app/src/chat/hermes_chat_repository.dart';
import 'package:hermes_app/src/chat/widgets/reasoning_block.dart';
import 'package:hermes_app/src/chat/widgets/thread_sidebar.dart';
import 'package:hermes_app/src/chat/widgets/tool_call_card.dart';
import 'package:hermes_app/src/profiles/hermes_profiles_repository.dart';
import 'package:hermes_app/src/share/share_controller.dart';
import 'package:hermes_app/src/share/shared_item.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/attachment_fixtures.dart';
import 'support/fake_chat_transport.dart';
import 'support/fake_hermes_server.dart';
import 'support/fake_share_inbox.dart';
import 'support/pump_chat.dart' show composerField, openThread;
import 'support/tooltip_finder.dart';

Finder get waitingForReasoning => find.byWidgetPredicate(
  (widget) => widget is ReasoningBlock && widget.active && widget.text.isEmpty,
);

typedef _SharedFiles = ({
  ShareController controller,
  FakeShareInbox inbox,
  List<SharedFile> files,
});

/// Sending through a [ChatTransport]: the streamed reply, from the composer
/// through the real widget tree, against a fake dashboard for the session
/// list and a hand-driven fake transport for the reply.
const _failedText = 'Something went wrong. Try sending it again.';
const _profileGoneText =
    'That profile is no longer available. Pick another one.';

void main() {
  late FakeHermesServer server;
  late FakeChatTransport transport;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    server = FakeHermesServer();
    transport = FakeChatTransport();
    server
      ..on(
        'GET',
        '/api/sessions',
        sessionListBody([
          sessionRow(id: 's1', title: 'Run failure', lastActive: 1780000600),
          sessionRow(id: 's2', title: 'Release notes', lastActive: 1780000100),
        ]),
      )
      ..on(
        'GET',
        '/api/sessions/s1/messages',
        messageListBody('s1', [
          messageRow(id: 1, role: 'user', content: 'Why did the run fail?'),
          messageRow(id: 2, role: 'assistant', content: 'A connection reset.'),
        ]),
      )
      ..on(
        'GET',
        '/api/sessions/s2/messages',
        messageListBody('s2', [
          messageRow(id: 3, role: 'user', content: 'Draft the release notes.'),
        ]),
      );
  });

  /// Runs [body], then lets the transcript's scroll timers fire.
  void chatTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      await body(tester);
      await tester.pump(const Duration(seconds: 1));
    });
  }

  /// Opens [open] once the threads are listed; the screen itself starts on
  /// the welcome view.
  Future<void> pumpChat(
    WidgetTester tester, {
    _SharedFiles? share,
    String? open = 'Run failure',
  }) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthController>(
            create: (_) => AuthController(),
          ),
          ChangeNotifierProvider<ShareController>(
            create: (_) =>
                share?.controller ?? ShareController(FakeShareInbox()),
          ),
        ],
        child: MaterialApp(
          builder: (_, child) => AppThemeScopes(child: child!),
          theme: buildHermesLightTheme(),
          home: ChatScreen(
            repository: HermesChatRepository(server.client().raw),
            transport: transport,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (open != null) await openThread(tester, open);
    if (share != null) {
      share.inbox.emit(share.files);
      await tester.pumpAndSettle();
    }
  }

  Future<void> send(WidgetTester tester, String text) async {
    await tester.enterText(composerField, text);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward));
    await tester.pump();
  }

  Future<void> emit(WidgetTester tester, FakeSend send, ChatEvent event) async {
    send.emit(event);
    await tester.pump();
  }

  Finder inTranscript(String text) => find.descendant(
    of: find.byType(Chat),
    matching: find.textContaining(text, findRichText: true),
  );

  List<ChatThread> sidebarThreads(WidgetTester tester) =>
      tester.widget<ThreadSidebar>(find.byType(ThreadSidebar)).threads;

  List<Object> transcriptMessages(WidgetTester tester) =>
      tester.widget<Chat>(find.byType(Chat)).chatController.messages;

  chatTest('a send shows the prompt and a thinking placeholder at once', (
    tester,
  ) async {
    await pumpChat(tester);

    await send(tester, 'Any news?');

    expect(inTranscript('Any news?'), findsOneWidget);
    expect(waitingForReasoning, findsOneWidget);
    expect(transport.sends.single.text, 'Any news?');
  });

  chatTest('no canned reply appears when a transport is present', (
    tester,
  ) async {
    await pumpChat(tester);
    await send(tester, 'Any news?');

    await tester.pump(const Duration(seconds: 2));

    expect(inTranscript('placeholder reply'), findsNothing);
    expect(waitingForReasoning, findsOneWidget);
  });

  chatTest('the composer clears on send', (tester) async {
    await pumpChat(tester);

    await send(tester, 'Any news?');

    final field = tester.widget<EditableText>(composerField);
    expect(field.controller.text, isEmpty);
  });

  chatTest('deltas stream text into the reply', (tester) async {
    await pumpChat(tester);
    await send(tester, 'Any news?');
    final reply = transport.sends.single;

    await emit(tester, reply, const ReplyStarted());
    expect(waitingForReasoning, findsOneWidget);

    await emit(tester, reply, const ReplyDelta('Nothing '));
    expect(waitingForReasoning, findsNothing);
    expect(inTranscript('Nothing'), findsOneWidget);

    await emit(tester, reply, const ReplyDelta('new.'));
    expect(inTranscript('Nothing new.'), findsOneWidget);

    await emit(tester, reply, const ReplyCompleted('Nothing new.'));
    expect(inTranscript('Nothing new.'), findsOneWidget);
    expect(waitingForReasoning, findsNothing);
  });

  chatTest('a MEDIA tag never shows as text and becomes a file after it', (
    tester,
  ) async {
    await pumpChat(tester);
    await send(tester, 'Make a report');
    final reply = transport.sends.single;

    await emit(tester, reply, const ReplyDelta('Done. MEDIA:/srv/rep'));
    expect(inTranscript('MEDIA'), findsNothing);
    expect(inTranscript('Done.'), findsOneWidget);
    expect(find.text('report.pdf'), findsNothing);

    await emit(tester, reply, const ReplyDelta('ort.pdf'));
    expect(inTranscript('MEDIA'), findsNothing);

    await emit(
      tester,
      reply,
      const ReplyCompleted('Done. MEDIA:/srv/report.pdf'),
    );
    expect(inTranscript('MEDIA'), findsNothing);
    expect(inTranscript('Done.'), findsOneWidget);
    expect(find.text('report.pdf'), findsOneWidget);
  });

  chatTest('a tool shows as a running card, then completes', (tester) async {
    await pumpChat(tester);
    await send(tester, 'Any news?');
    final reply = transport.sends.single;

    await emit(tester, reply, const ToolStarted(name: 'web_search'));
    var card = tester.widget<ToolCallCard>(find.byType(ToolCallCard));
    expect(card.call.name, 'web_search');
    expect(card.call.status, ToolCallStatus.running);

    await emit(tester, reply, const ToolFinished(name: 'web_search'));
    card = tester.widget<ToolCallCard>(find.byType(ToolCallCard));
    expect(card.call.status, ToolCallStatus.completed);

    await emit(tester, reply, const ReplyDelta('Found it.'));
    expect(find.byType(ToolCallCard), findsOneWidget);
    expect(inTranscript('Found it.'), findsOneWidget);
  });

  chatTest('a failed tool shows an error card', (tester) async {
    await pumpChat(tester);
    await send(tester, 'Any news?');
    final reply = transport.sends.single;

    await emit(tester, reply, const ToolStarted(name: 'web_search'));
    await emit(
      tester,
      reply,
      const ToolFinished(name: 'web_search', failed: true),
    );

    final card = tester.widget<ToolCallCard>(find.byType(ToolCallCard));
    expect(card.call.status, ToolCallStatus.error);
  });

  chatTest('a failed completion shows the reply as an error', (tester) async {
    await pumpChat(tester);
    await send(tester, 'Any news?');
    final reply = transport.sends.single;

    await emit(tester, reply, const ReplyDelta('Let me'));
    await emit(
      tester,
      reply,
      const ReplyCompleted('Model unavailable', failed: true),
    );

    expect(inTranscript('Let me'), findsOneWidget);
    expect(inTranscript('Model unavailable'), findsOneWidget);
    final last = transcriptMessages(tester).last as TextMessage;
    expect(last.metadata, containsPair(kMetaError, 'Model unavailable'));
    expect(last.metadata?[kMetaFinishedAt], isA<DateTime>());
  });

  chatTest('a dropped stream marks the reply as an error', (tester) async {
    await pumpChat(tester);
    await send(tester, 'Any news?');

    transport.sends.single.fail();
    await tester.pump();

    expect(inTranscript(_failedText), findsOneWidget);
    expect(waitingForReasoning, findsNothing);
    final last = transcriptMessages(tester).last as TextMessage;
    expect(last.metadata, containsPair(kMetaFailure, 'generic'));
    expect(last.metadata?[kMetaFinishedAt], isA<DateTime>());
  });

  chatTest('a profile that no longer exists is explained, not retried', (
    tester,
  ) async {
    await pumpChat(tester);
    await send(tester, 'Any news?');

    transport.sends.single.fail(const ProfileUnavailableException());
    await tester.pump();

    expect(inTranscript(_profileGoneText), findsOneWidget);
    expect(inTranscript(_failedText), findsNothing);
    expect(inTranscript('Any news?'), findsOneWidget);
    expect(waitingForReasoning, findsNothing);
    final last = transcriptMessages(tester).last as TextMessage;
    expect(last.metadata, containsPair(kMetaFailure, 'profileUnavailable'));
    expect(last.metadata?[kMetaFinishedAt], isA<DateTime>());
    expect(transport.sends, hasLength(1));
  });

  chatTest('a stream that ends without a completion is an error', (
    tester,
  ) async {
    await pumpChat(tester);
    await send(tester, 'Any news?');
    final reply = transport.sends.single;

    await emit(tester, reply, const ReplyDelta('Half an ans'));
    reply.finish();
    await tester.pump();

    expect(inTranscript('Half an ans'), findsOneWidget);
    expect(inTranscript(_failedText), findsOneWidget);
    final last = transcriptMessages(tester).last as TextMessage;
    expect(last.metadata, containsPair(kMetaFailure, 'generic'));
    expect(last.metadata?[kMetaFinishedAt], isA<DateTime>());
  });

  chatTest('the user can send again after a dropped stream', (tester) async {
    await pumpChat(tester);
    await send(tester, 'Any news?');
    transport.sends.single.fail();
    await tester.pump();

    await send(tester, 'Try again');
    final retry = transport.sends.last;
    await emit(tester, retry, const ReplyDelta('Here you go.'));
    await emit(tester, retry, const ReplyCompleted('Here you go.'));

    expect(transport.sends, hasLength(2));
    expect(inTranscript('Here you go.'), findsOneWidget);
    expect(inTranscript(_failedText), findsOneWidget);
  });

  chatTest('sending to a server thread passes its id', (tester) async {
    await pumpChat(tester);

    await send(tester, 'And then?');

    expect(transport.sends.single.threadId, 's1');
  });

  chatTest('a send into a loaded thread appends after its messages', (
    tester,
  ) async {
    await pumpChat(tester);

    await send(tester, 'And then?');
    await emit(tester, transport.sends.single, const ReplyCompleted('Then.'));

    expect(inTranscript('Why did the run fail?'), findsOneWidget);
    expect(inTranscript('A connection reset.'), findsOneWidget);
    expect(inTranscript('And then?'), findsOneWidget);
    expect(inTranscript('Then.'), findsOneWidget);
  });

  chatTest('sending to a new local thread passes no id', (tester) async {
    await pumpChat(tester);
    await tester.tap(find.text('New chat'));
    await tester.pumpAndSettle();

    await send(tester, 'Fresh start');

    expect(transport.sends.single.threadId, isNull);
  });

  group('a new thread bound by the dashboard', () {
    Future<FakeSend> startNewThread(WidgetTester tester) async {
      await pumpChat(tester);
      await tester.tap(find.text('New chat'));
      await tester.pumpAndSettle();
      await send(tester, 'Fresh start');
      return transport.sends.single;
    }

    chatTest('takes the dashboard id, keeping a single row', (tester) async {
      final reply = await startNewThread(tester);

      await emit(tester, reply, const ThreadBound('dash-1'));

      final threads = sidebarThreads(tester);
      expect(threads, hasLength(3));
      expect(threads.map((t) => t.id), contains('dash-1'));
      expect(threads.map((t) => t.title), contains('Fresh start'));
    });

    chatTest('gets the next send under that id', (tester) async {
      final reply = await startNewThread(tester);
      await emit(tester, reply, const ThreadBound('dash-1'));
      await emit(tester, reply, const ReplyCompleted('Hello'));

      await send(tester, 'Next');

      expect(transport.sends.last.threadId, 'dash-1');
    });

    chatTest('keeps streaming into the same transcript', (tester) async {
      final reply = await startNewThread(tester);

      await emit(tester, reply, const ThreadBound('dash-1'));
      await emit(tester, reply, const ReplyDelta('Hello'));

      expect(inTranscript('Fresh start'), findsOneWidget);
      expect(inTranscript('Hello'), findsOneWidget);
    });

    chatTest('keeps its transcript when opened again', (tester) async {
      final reply = await startNewThread(tester);
      await emit(tester, reply, const ThreadBound('dash-1'));
      await emit(tester, reply, const ReplyCompleted('Hello'));

      await tester.tap(find.text('Release notes'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(ThreadSidebar),
          matching: find.text('Fresh start'),
        ),
      );
      await tester.pumpAndSettle();

      expect(inTranscript('Hello'), findsOneWidget);
      expect(
        server.requestsTo('GET', '/api/sessions/dash-1/messages'),
        isEmpty,
      );
    });

    chatTest('is titled by the dashboard in the sidebar and top bar', (
      tester,
    ) async {
      final reply = await startNewThread(tester);
      await emit(tester, reply, const ThreadBound('dash-1'));

      await emit(tester, reply, const ThreadTitled('Getting started'));

      expect(find.text('Getting started'), findsNWidgets(2));
      expect(
        sidebarThreads(tester).map((t) => t.title),
        contains('Getting started'),
      );
    });
  });

  chatTest('a title for a server thread renames it', (tester) async {
    await pumpChat(tester);
    await send(tester, 'And then?');

    await emit(tester, transport.sends.single, const ThreadTitled('Renamed'));

    expect(find.text('Renamed'), findsNWidgets(2));
    expect(find.text('Run failure'), findsNothing);
  });

  chatTest('a reply keeps its thread when the user switches away', (
    tester,
  ) async {
    await pumpChat(tester);
    await send(tester, 'And then?');
    final reply = transport.sends.single;
    await emit(tester, reply, const ReplyDelta('Streaming '));

    await tester.tap(find.text('Release notes'));
    await tester.pump(const Duration(milliseconds: 100));
    await emit(tester, reply, const ReplyDelta('on'));
    await emit(tester, reply, const ReplyCompleted('Streaming on'));

    expect(inTranscript('Streaming'), findsNothing);
    expect(inTranscript('Draft the release notes.'), findsOneWidget);

    await tester.tap(find.text('Run failure'));
    await tester.pumpAndSettle();
    expect(inTranscript('Streaming on'), findsOneWidget);
    expect(waitingForReasoning, findsNothing);
  });

  chatTest('a thread opened mid-stream shows the reply so far', (tester) async {
    await pumpChat(tester);
    await send(tester, 'And then?');
    final reply = transport.sends.single;
    await tester.tap(find.text('Release notes'));
    await tester.pump(const Duration(milliseconds: 100));

    await emit(tester, reply, const ReplyDelta('Partial'));
    await tester.tap(find.text('Run failure'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(inTranscript('Partial'), findsOneWidget);
  });

  chatTest('replies stay beside their prompt when threads reply at once', (
    tester,
  ) async {
    await pumpChat(tester);

    await send(tester, 'FIRSTQ');
    await tester.tap(find.text('Release notes'));
    await tester.pump(const Duration(milliseconds: 100));
    await send(tester, 'SECONDQ');
    final [first, second] = transport.sends;
    await emit(tester, second, const ReplyCompleted('SECONDA'));
    await emit(tester, first, const ReplyDelta('FIRST'));
    await emit(tester, first, const ReplyCompleted('FIRSTA'));

    double top(String text) {
      final found = find.descendant(
        of: find.byType(Chat),
        matching: find.text(text, findRichText: true),
      );
      expect(found, findsOneWidget);
      return tester.getTopLeft(found).dy;
    }

    expect(top('SECONDQ'), lessThan(top('SECONDA')));
    expect(waitingForReasoning, findsNothing);

    await tester.tap(find.text('Run failure'));
    await tester.pumpAndSettle();
    expect(top('FIRSTQ'), lessThan(top('FIRSTA')));
    expect(waitingForReasoning, findsNothing);
  });

  group('attachments', () {
    late Directory dir;

    setUp(() => dir = tempDir('chat_attachments'));

    File fileOf(String name, List<int> bytes) => writeTemp(dir, name, bytes);

    Future<_SharedFiles> sharing(List<SharedFile> files) async {
      final inbox = FakeShareInbox();
      final controller = ShareController(inbox);
      await controller.start();
      return (controller: controller, inbox: inbox, files: files);
    }

    chatTest(
      'startup sharing waits for the owning profile and opens its draft',
      (tester) async {
        final active = Completer<FakeResponse>();
        server
          ..on(
            'GET',
            '/api/profiles',
            profileListBody([profileRow(name: 'work')]),
          )
          ..onRequest('GET', '/api/profiles/active', (_) => active.future);
        final share = ShareController(
          FakeShareInbox([
            const SharedText('Review the startup report'),
            const SharedFile(
              path: '/tmp/startup-report.pdf',
              name: 'startup-report.pdf',
            ),
          ]),
        );
        await share.start();
        tester.view.physicalSize = const Size(400, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider<AuthController>(
                create: (_) => AuthController(),
              ),
              ChangeNotifierProvider<ShareController>(create: (_) => share),
            ],
            child: MaterialApp(
              builder: (_, child) => AppThemeScopes(child: child!),
              theme: buildHermesLightTheme(),
              home: ChatScreen(
                repository: HermesChatRepository(server.client().raw),
                profiles: HermesProfilesRepository(server.client().raw),
                transport: transport,
              ),
            ),
          ),
        );
        await tester.pump();

        expect(share.hasPending, isTrue);
        active.complete((status: 200, body: activeProfileBody(active: 'work')));
        await tester.pumpAndSettle();

        expect(
          tester.widget<EditableText>(composerField).controller.text,
          'Review the startup report',
        );
        expect(find.tooltip('Remove startup-report.pdf'), findsOneWidget);
        expect(find.byType(BackButton), findsOneWidget);
        expect(
          tester
              .widget<ThreadSidebar>(
                find.byType(ThreadSidebar, skipOffstage: false),
              )
              .searchProfile,
          'work',
        );
        expect(share.hasPending, isFalse);
        expect(transport.sends, isEmpty);
      },
    );

    chatTest('an attachments-only send hands the file to the transport', (
      tester,
    ) async {
      final report = fileOf('report.pdf', List.filled(120 * 1024, 7));
      await pumpChat(
        tester,
        share: await sharing([
          SharedFile(
            path: report.path,
            name: 'report.pdf',
            mimeType: 'application/pdf',
          ),
        ]),
      );

      await tester.tap(find.byIcon(Icons.arrow_upward));
      await tester.pump();

      final sent = transport.sends.single;
      expect(sent.text, isEmpty);
      final attachment = sent.attachments.single;
      expect(attachment.name, 'report.pdf');
      expect(attachment.kind, AttachmentKind.file);
      expect(attachment.mimeType, 'application/pdf');
      expect((await tester.runAsync(attachment.read))!, hasLength(120 * 1024));
      expect(find.tooltip('Remove report.pdf'), findsNothing);
    });

    chatTest('the sent message shows the file as a card with its size', (
      tester,
    ) async {
      final report = fileOf('report.pdf', List.filled(120 * 1024, 7));
      await pumpChat(
        tester,
        share: await sharing([
          SharedFile(path: report.path, name: 'report.pdf'),
        ]),
      );

      await tester.tap(find.byIcon(Icons.arrow_upward));
      await tester.pump();

      expect(inTranscript('report.pdf'), findsOneWidget);
      expect(inTranscript('120 KB'), findsOneWidget);
      expect(inTranscript('Files (names only'), findsNothing);
    });

    chatTest('an image goes with the typed text and shows as a thumbnail', (
      tester,
    ) async {
      final photo = fileOf('photo.png', kTinyPng);
      await pumpChat(
        tester,
        share: await sharing([
          SharedFile(
            path: photo.path,
            name: 'photo.png',
            mimeType: 'image/png',
            isImage: true,
          ),
        ]),
      );

      await send(tester, 'what is this?');

      final sent = transport.sends.single;
      expect(sent.text, 'what is this?');
      expect(sent.attachments.single.kind, AttachmentKind.image);
      expect(inTranscript('what is this?'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(Chat),
          matching: find.byType(Image, skipOffstage: false),
        ),
        findsOneWidget,
      );
    });

    chatTest('a send with several files hands them over in order', (
      tester,
    ) async {
      final a = fileOf('a.txt', [1]);
      final b = fileOf('b.txt', [2]);
      await pumpChat(
        tester,
        share: await sharing([
          SharedFile(path: a.path, name: 'a.txt'),
          SharedFile(path: b.path, name: 'b.txt'),
        ]),
      );

      await send(tester, 'both');

      expect(transport.sends.single.attachments.map((a) => a.name), [
        'a.txt',
        'b.txt',
      ]);
    });

    chatTest('a file over 25 MB is refused and the composer keeps it', (
      tester,
    ) async {
      final big = File('${dir.path}/big.bin');
      big.openSync(mode: FileMode.write)
        ..truncateSync(kMaxAttachmentBytes + 1)
        ..closeSync();
      await pumpChat(
        tester,
        share: await sharing([SharedFile(path: big.path, name: 'big.bin')]),
      );

      await send(tester, 'take a look');

      expect(
        find.text("big.bin is larger than 25 MB and can't be sent."),
        findsOneWidget,
      );
      expect(transport.sends, isEmpty);
      expect(find.tooltip('Remove big.bin'), findsOneWidget);
      expect(find.text('take a look'), findsOneWidget);
      // Only the two stored messages of the open thread.
      expect(transcriptMessages(tester), hasLength(2));
    });

    chatTest('a file that has gone is named and nothing is sent', (
      tester,
    ) async {
      await pumpChat(
        tester,
        share: await sharing([
          SharedFile(path: '${dir.path}/gone.txt', name: 'gone.txt'),
        ]),
      );

      await tester.tap(find.byIcon(Icons.arrow_upward));
      await tester.pump();

      expect(
        find.text('Could not attach gone.txt: the file could not be read.'),
        findsOneWidget,
      );
      expect(transport.sends, isEmpty);
      expect(find.tooltip('Remove gone.txt'), findsOneWidget);
    });

    chatTest('a shared file stays with the conversation it was received in', (
      tester,
    ) async {
      final report = fileOf('report.pdf', [1, 2, 3]);
      await pumpChat(
        tester,
        share: await sharing([
          SharedFile(path: report.path, name: 'report.pdf'),
        ]),
      );

      await openThread(tester, 'Release notes');
      expect(find.tooltip('Remove report.pdf'), findsNothing);
      await openThread(tester, 'Run failure');

      expect(find.tooltip('Remove report.pdf'), findsOneWidget);
      expect(transport.sends, isEmpty);
    });

    chatTest('a rejected attachment is shown as the reply', (tester) async {
      final report = fileOf('report.pdf', [1, 2, 3]);
      await pumpChat(
        tester,
        share: await sharing([
          SharedFile(path: report.path, name: 'report.pdf'),
        ]),
      );
      await send(tester, 'read this');

      transport.sends.single.fail(
        const AttachmentException('Could not attach report.pdf: disk full'),
      );
      await tester.pump();

      expect(
        inTranscript('Could not attach report.pdf: disk full'),
        findsOneWidget,
      );
      expect(inTranscript(_failedText), findsNothing);
      expect(waitingForReasoning, findsNothing);
    });
  });
}
