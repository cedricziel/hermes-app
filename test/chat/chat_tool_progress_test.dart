import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_controller.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/chat_transport.dart';
import 'package:hermes_app/src/chat/tool_progress.dart';
import 'package:hermes_app/src/notifications/attention_notifier.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/fake_chat_transport.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeChatTransport transport;
  late AttentionNotifier attention;
  late ValueNotifier<bool> activity;
  late ChatController chat;
  late List<String> reports;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    transport = FakeChatTransport();
    reports = [];
    activity = ValueNotifier(true);
    attention = AttentionNotifier(
      service: null,
      settings: null,
      onOpen: (_) {},
    );
    chat = ChatController(
      transport: transport,
      activity: activity,
      attention: attention,
      report: reports.add,
    );
  });

  tearDown(() {
    chat.dispose();
    activity.dispose();
    attention.dispose();
  });

  /// A prompt sent in a new chat, the reply's stream, and two calls running.
  Future<(ChatThread, FakeSend)> twoRunningCalls() async {
    chat.newThread();
    await chat.submit('index it', const []);
    final send = transport.sends.single;
    send
      ..emit(const ThreadBound('stored'))
      ..emit(const ReplyStarted())
      ..emit(
        const ToolStarted(
          id: 'call-a',
          name: 'index_repository',
          runtimeId: 'runtime',
        ),
      )
      ..emit(
        const ToolStarted(id: 'call-b', name: 'download', runtimeId: 'runtime'),
      );
    await pumpEventQueue();
    return (chat.selectedThread!, send);
  }

  ToolProgressUpdated progress(
    String id, {
    int? percent = 42,
    String? message,
  }) => ToolProgressUpdated(
    toolId: id,
    progress: ToolProgress(
      progress: (percent ?? 1).toDouble(),
      total: 100,
      percent: percent,
      message: message,
    ),
    runtimeId: 'runtime',
  );

  test('a report lands on the call it names and not another', () async {
    final (_, send) = await twoRunningCalls();

    send.emit(progress('call-a', percent: 42, message: 'Indexing lib/src'));
    await pumpEventQueue();

    expect(chat.toolProgress.forCall('call-a')?.percent, 42);
    expect(chat.toolProgress.forCall('call-a')?.message, 'Indexing lib/src');
    expect(chat.toolProgress.forCall('call-b'), isNull);
  });

  test(
    'a progress frame notifies no chat listener and changes no message',
    () async {
      final (thread, send) = await twoRunningCalls();
      final shown = chat.controllerFor(thread).messages.toList();
      var notifications = 0;
      void count() => notifications++;
      chat.addListener(count);
      addTearDown(() => chat.removeListener(count));

      for (var i = 0; i <= 20; i++) {
        send.emit(
          progress('call-a', percent: i * 5, message: 'Indexing $i of 20'),
        );
      }
      await pumpEventQueue();

      expect(notifications, 0);
      expect(chat.controllerFor(thread).messages, shown);
      expect(chat.toolProgress.forCall('call-a')?.percent, 100);
      expect(chat.toolProgress.forCall('call-a')?.message, 'Indexing 20 of 20');
    },
  );

  test(
    'the report of a settled call is dropped and a late frame ignored',
    () async {
      final (_, send) = await twoRunningCalls();
      send.emit(progress('call-a'));
      await pumpEventQueue();
      expect(chat.toolProgress.forCall('call-a'), isNotNull);

      send.emit(const ToolFinished(id: 'call-a', name: 'index_repository'));
      await pumpEventQueue();
      expect(chat.toolProgress.forCall('call-a'), isNull);
      // The other call keeps what it has, if anything.
      expect(chat.toolProgress.forCall('call-b'), isNull);

      send.emit(progress('call-a', percent: 90, message: 'Too late'));
      await pumpEventQueue();
      expect(chat.toolProgress.forCall('call-a'), isNull);
    },
  );

  test('a report for a call the reply does not run is not stored', () async {
    final (_, send) = await twoRunningCalls();
    send.emit(progress('unknown-call'));
    await pumpEventQueue();
    expect(chat.toolProgress.forCall('unknown-call'), isNull);
  });

  test('the end of the turn drops every report', () async {
    final (_, send) = await twoRunningCalls();
    send.emit(progress('call-a'));
    send.emit(progress('call-b', percent: 10));
    await pumpEventQueue();
    expect(chat.toolProgress.isEmpty, isFalse);

    send.emit(const ReplyCompleted('Indexed 20 files.'));
    await pumpEventQueue();

    expect(chat.toolProgress.isEmpty, isTrue);
  });

  test('a stop or a lost turn drops every report', () async {
    final (_, send) = await twoRunningCalls();
    send.emit(progress('call-a'));
    await pumpEventQueue();

    send.emit(const ReplyCompleted('', stopped: true));
    await pumpEventQueue();

    expect(chat.toolProgress.isEmpty, isTrue);
  });

  test('suspending the chat drops every report', () async {
    final (_, send) = await twoRunningCalls();
    send.emit(progress('call-a'));
    await pumpEventQueue();
    expect(chat.toolProgress.isEmpty, isFalse);

    activity.value = false;
    await pumpEventQueue();

    expect(chat.toolProgress.isEmpty, isTrue);
  });

  test('neither a report nor the store prints its text or an id', () {
    final report = ToolProgress(
      progress: 1,
      total: 2,
      percent: 50,
      message: 'Indexing a secret folder',
    );
    final store = ToolProgressStore()..update('call-secret-id', report);
    addTearDown(store.dispose);

    for (final text in [report.toString(), store.toString()]) {
      expect(text, isNot(contains('secret')));
      expect(text, isNot(contains('call-secret-id')));
    }
  });
}
