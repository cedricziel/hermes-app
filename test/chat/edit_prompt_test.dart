import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_controller.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/gateway/gateway_rpc_client.dart'
    show GatewayRpcException;
import 'package:hermes_app/src/chat/hermes_chat_repository.dart';
import 'package:hermes_app/src/chat/widgets/message_actions.dart';
import 'package:hermes_app/src/notifications/attention_notifier.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/fake_chat_transport.dart';
import '../support/fake_hermes_server.dart';
import '../support/fake_notification_service.dart';

/// A transport whose [undoLastTurn] throws at the given 1-based call, so a
/// sequence can be refused in the middle.
class _FailingUndoTransport extends FakeChatTransport {
  _FailingUndoTransport(this.failAt);

  final int failAt;
  var calls = 0;

  @override
  Future<int?> undoLastTurn(
    String threadId, {
    String? profile,
    bool retry = false,
  }) async {
    calls++;
    if (calls == failAt) {
      throw const GatewayRpcException(4009, 'turn still running');
    }
    return super.undoLastTurn(threadId, profile: profile, retry: retry);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeHermesServer server;
  late FakeChatTransport transport;
  late FakeNotificationService notifications;
  late AttentionNotifier attention;
  late ChatController chat;
  late ChatThread thread;
  String? prefilled;

  Future<void> openChat({
    FakeChatTransport? withTransport,
    List<Map<String, Object?>>? rows,
    List<String>? reports,
  }) async {
    server = FakeHermesServer()
      ..on(
        'GET',
        '/api/sessions',
        sessionListBody([sessionRow(id: 's1', title: 'Plan')]),
      )
      ..on(
        'GET',
        '/api/sessions/s1/messages',
        messageListBody(
          's1',
          rows ??
              [
                messageRow(
                  id: 1,
                  role: 'user',
                  content: 'First prompt',
                  timestamp: 1780000001,
                ),
                messageRow(
                  id: 2,
                  role: 'assistant',
                  content: 'First answer',
                  timestamp: 1780000002,
                ),
                messageRow(
                  id: 3,
                  role: 'user',
                  content: 'Second prompt',
                  timestamp: 1780000003,
                ),
                messageRow(
                  id: 4,
                  role: 'assistant',
                  content: 'Second answer',
                  timestamp: 1780000004,
                ),
                messageRow(
                  id: 5,
                  role: 'user',
                  content: 'Third prompt',
                  timestamp: 1780000005,
                ),
                messageRow(
                  id: 6,
                  role: 'assistant',
                  content: 'Third answer',
                  timestamp: 1780000006,
                ),
                messageRow(
                  id: 7,
                  role: 'user',
                  content: 'Fourth prompt',
                  timestamp: 1780000007,
                ),
                messageRow(
                  id: 8,
                  role: 'assistant',
                  content: 'Fourth answer',
                  timestamp: 1780000008,
                ),
              ],
        ),
      );
    transport = withTransport ?? FakeChatTransport();
    notifications = FakeNotificationService();
    attention = AttentionNotifier(
      service: notifications,
      settings: null,
      onOpen: (_) {},
    );
    chat = ChatController(
      repository: HermesChatRepository(server.client().raw),
      transport: transport,
      attention: attention,
      report: reports?.add ?? (_) {},
      onPrefill: (text) => prefilled = text,
      reconnectRetry: const Duration(hours: 1),
    );
    addTearDown(() {
      chat.dispose();
      attention.dispose();
    });
    await chat.loadThreads('default');
    chat.select('s1');
    await pumpEventQueue();
    await chat.refreshActive();
    thread = chat.selectedThread!;
  }

  List<ChatMessage> prompts() =>
      thread.messages.where((m) => m.isPrompt).toList();

  setUp(() {
    prefilled = null;
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('editing the first of four prompts undoes the three later turns and '
      'the prompt itself, pre-fills it and sends nothing', () async {
    await openChat();
    final target = prompts().first;
    final plan = chat.promptEditPlan(thread, target.id);

    expect(plan, isNotNull);
    expect(plan!.text, 'First prompt');
    expect(plan.droppedTurns, 3);

    await chat.editPrompt(thread, target.id);
    await pumpEventQueue();

    expect(transport.undos, hasLength(4));
    expect(transport.undos.every((undo) => !undo.$2), isTrue);
    expect(transport.sends, isEmpty);
    expect(prefilled, 'First prompt');
    expect(prompts(), isEmpty);
  });

  test(
    'the last prompt needs no drop and keeps the last-prompt path',
    () async {
      await openChat();
      final target = prompts().last;

      expect(chat.promptEditPlan(thread, target.id)!.droppedTurns, 0);
      expect(chat.canEditLastPrompt(thread), isTrue);

      await chat.editPrompt(thread, target.id);
      await pumpEventQueue();

      expect(transport.undos, hasLength(1));
      expect(prefilled, 'Fourth prompt');
    },
  );

  test('never undoes past the chosen prompt', () async {
    await openChat();
    final target = prompts()[1];

    await chat.editPrompt(thread, target.id);
    await pumpEventQueue();

    expect(transport.undos, hasLength(3));
    expect(prompts().map((m) => m.content), ['First prompt']);
    expect(prefilled, 'Second prompt');
  });

  test('a refusal in the middle stops the sequence and reports the turn '
      'problem', () async {
    final failing = _FailingUndoTransport(2);
    await openChat(withTransport: failing);
    final target = prompts().first;

    await chat.editPrompt(thread, target.id);
    await pumpEventQueue();

    expect(failing.calls, 2);
    expect(prefilled, isNull);
    expect(transport.sends, isEmpty);
    expect(
      chat.turnActionStatus(thread).problem,
      const TurnActionProblem(TurnAction.edit, TurnProblemKind.busy),
    );
  });

  test('a server without undo keeps the cannot-edit wording and changes '
      'nothing', () async {
    final reports = <String>[];
    await openChat(reports: reports);
    transport.undoRemoved = null;
    final target = prompts().first;
    final before = thread.messages.length;

    await chat.editPrompt(thread, target.id);
    await pumpEventQueue();

    expect(transport.undos, hasLength(1));
    expect(
      reports,
      contains(
        "This Hermes server can't edit prompts. "
        'Update Hermes to edit.',
      ),
    );
    expect(prefilled, isNull);
    expect(thread.messages, hasLength(before));
  });

  test('nothing is planned while a reply runs', () async {
    await openChat();
    final target = prompts().first;
    expect(chat.promptEditPlan(thread, target.id), isNotNull);
    expect(chat.submit('Another turn', const []), isTrue);
    await pumpEventQueue();

    expect(thread.isReplying, isTrue);
    expect(chat.promptEditPlan(thread, target.id), isNull);
  });

  test('nothing is planned while the durable queue holds a prompt', () async {
    await openChat();
    final target = prompts().first;
    expect(chat.submit('A running turn', const []), isTrue);
    await pumpEventQueue();
    expect(thread.isReplying, isTrue);
    expect(chat.submit('A queued prompt', const []), isTrue);
    await pumpEventQueue();

    expect(chat.queuedIn(thread), hasLength(1));
    expect(chat.promptEditPlan(thread, target.id), isNull);
  });

  test(
    'nothing is planned while the server may still run the last turn',
    () async {
      await openChat();
      final target = prompts().first;
      final lastReply = thread.messages.last;
      lastReply
        ..status = MessageStatus.error
        ..serverMayRun = true;

      expect(chat.turnActionsHeld(thread), isTrue);
      expect(chat.promptEditPlan(thread, target.id), isNull);
    },
  );

  test('nothing is planned for a chat that is not remote', () async {
    await openChat();
    chat.newThread();
    final draft = chat.selectedThread!;
    expect(chat.submit('A draft prompt', const []), isTrue);
    await pumpEventQueue();

    expect(draft.remote, isFalse);
    expect(chat.promptEditPlan(draft, draft.messages.first.id), isNull);
  });

  test('nothing is planned for a command prompt', () async {
    await openChat(
      rows: [
        messageRow(
          id: 1,
          role: 'user',
          content: '/help',
          timestamp: 1780000001,
        ),
        messageRow(
          id: 2,
          role: 'assistant',
          content: 'Help',
          timestamp: 1780000002,
        ),
      ],
    );

    expect(chat.promptEditPlan(thread, prompts().single.id), isNull);
  });

  test('nothing is planned while a turn of another client may run', () async {
    await openChat();
    final target = prompts().first;
    expect(chat.promptEditPlan(thread, target.id), isNotNull);

    transport.active['s1'] = 'working';
    await chat.refreshActive();

    expect(chat.promptEditPlan(thread, target.id), isNull);
  });
}
