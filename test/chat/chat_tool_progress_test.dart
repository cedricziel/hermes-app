import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/app_lock/app_lock_controller.dart';
import 'package:hermes_app/src/chat/chat_controller.dart';
import 'package:hermes_app/src/chat/chat_models.dart';
import 'package:hermes_app/src/chat/chat_transport.dart';
import 'package:hermes_app/src/chat/tool_progress.dart';
import 'package:hermes_app/src/notifications/attention_notifier.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/fake_chat_transport.dart';

/// App Lock the test covers on demand.
class _Lock extends AppLockController {
  _Lock() : super(coverWhenInactive: false);

  var _held = false;

  @override
  bool get locked => _held;

  @override
  bool get covered => _held;

  void hold(bool value) {
    _held = value;
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeChatTransport transport;
  late AttentionNotifier attention;
  late ValueNotifier<bool> activity;
  late _Lock lock;
  late ChatController chat;
  late List<String> reports;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    transport = FakeChatTransport();
    reports = [];
    activity = ValueNotifier(true);
    lock = _Lock();
    attention = AttentionNotifier(
      service: null,
      settings: null,
      onOpen: (_) {},
    );
    chat = ChatController(
      transport: transport,
      activity: activity,
      appLock: lock,
      attention: attention,
      report: reports.add,
    );
  });

  tearDown(() {
    chat.dispose();
    activity.dispose();
    attention.dispose();
    lock.dispose();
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

  ToolProgressUpdated bare(String id) => ToolProgressUpdated(
    toolId: id,
    progress: const ToolProgress(progress: 3, total: 12),
    runtimeId: 'runtime',
  );

  ToolProgress? report(String id) =>
      chat.toolProgress.forCall(id, runtimeId: 'runtime');

  test('a report lands on the call it names and not another', () async {
    final (_, send) = await twoRunningCalls();

    send.emit(progress('call-a', percent: 42, message: 'Indexing lib/src'));
    await pumpEventQueue();

    expect(report('call-a')?.percent, 42);
    expect(report('call-a')?.message, 'Indexing lib/src');
    expect(report('call-b'), isNull);
  });

  test('the same tool id in another runtime session is another call', () async {
    final (_, send) = await twoRunningCalls();
    send.emit(progress('call-a', percent: 42));
    await pumpEventQueue();
    expect(report('call-a')?.percent, 42);

    // A frame of another session for the same Hermes id does not land on this
    // chat's call: the store is keyed by the pair.
    send.emit(
      const ToolProgressUpdated(
        toolId: 'call-a',
        progress: ToolProgress(progress: 1, total: 2, percent: 50),
        runtimeId: 'other-runtime',
      ),
    );
    await pumpEventQueue();
    expect(report('call-a')?.percent, 42);
    expect(
      chat.toolProgress.forCall('call-a', runtimeId: 'other-runtime'),
      isNull,
    );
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
      expect(report('call-a')?.percent, 100);
      expect(report('call-a')?.message, 'Indexing 20 of 20');
    },
  );

  test(
    'a report with nothing to draw is not stored and notifies nobody',
    () async {
      final (_, send) = await twoRunningCalls();
      var notifications = 0;
      void count() => notifications++;
      chat.toolProgress.addListener(count);
      addTearDown(() => chat.toolProgress.removeListener(count));

      for (var i = 0; i < 10; i++) {
        send.emit(bare('call-a'));
      }
      await pumpEventQueue();

      expect(chat.toolProgress.isEmpty, isTrue);
      expect(notifications, 0);

      // A bar the server stopped stating does not stay up.
      send.emit(progress('call-a', percent: 42));
      await pumpEventQueue();
      expect(report('call-a')?.percent, 42);
      send.emit(bare('call-a'));
      await pumpEventQueue();
      expect(report('call-a'), isNull);
    },
  );

  test(
    'the report of a settled call is dropped while another call keeps its own',
    () async {
      final (_, send) = await twoRunningCalls();
      send.emit(progress('call-a'));
      send.emit(progress('call-b', percent: 10, message: 'Downloading'));
      await pumpEventQueue();
      expect(report('call-a'), isNotNull);
      expect(report('call-b')?.percent, 10);

      send.emit(const ToolFinished(id: 'call-a', name: 'index_repository'));
      await pumpEventQueue();
      expect(report('call-a'), isNull);
      expect(report('call-b')?.percent, 10);

      send.emit(progress('call-a', percent: 90, message: 'Too late'));
      await pumpEventQueue();
      expect(report('call-a'), isNull);
      expect(report('call-b')?.percent, 10);
    },
  );

  test('the same report twice costs one update', () async {
    final (_, send) = await twoRunningCalls();
    var notifications = 0;
    void count() => notifications++;
    chat.toolProgress.addListener(count);
    addTearDown(() => chat.toolProgress.removeListener(count));

    send.emit(progress('call-a', percent: 42, message: 'Indexing lib/src'));
    await pumpEventQueue();
    expect(notifications, 1);

    // The gateway throttles but can repeat itself; a report that says the same
    // as the last one rebuilds nothing.
    send.emit(progress('call-a', percent: 42, message: 'Indexing lib/src'));
    await pumpEventQueue();
    expect(notifications, 1);
    expect(report('call-a')?.percent, 42);
  });

  test('a report for a call the reply does not run is not stored', () async {
    final (_, send) = await twoRunningCalls();
    send.emit(progress('unknown-call'));
    await pumpEventQueue();
    expect(report('unknown-call'), isNull);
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

  test('App Lock drops every report', () async {
    final (_, send) = await twoRunningCalls();
    send.emit(
      progress('call-a', percent: 42, message: 'Reading /srv/secret/key.pem'),
    );
    await pumpEventQueue();
    expect(report('call-a')?.message, 'Reading /srv/secret/key.pem');

    lock.hold(true);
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
