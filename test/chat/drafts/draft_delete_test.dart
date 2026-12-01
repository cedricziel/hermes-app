import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_controller.dart';
import 'package:hermes_app/src/chat/hermes_chat_repository.dart';
import 'package:hermes_app/src/notifications/attention_notifier.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/fake_chat_transport.dart';
import '../../support/fake_hermes_server.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeHermesServer server;
  late AttentionNotifier attention;
  final deletedDrafts = <(String, String?)>[];
  final deletedQueues = <String>[];

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    deletedDrafts.clear();
    deletedQueues.clear();
    server = FakeHermesServer()
      ..on(
        'GET',
        '/api/sessions',
        sessionListBody([
          sessionRow(id: 's1', title: 'Delete me'),
          sessionRow(id: 's2', title: 'Keep me'),
        ]),
      )
      ..on('GET', '/api/sessions/s1/messages', messageListBody('s1', []))
      ..on('GET', '/api/sessions/s2/messages', messageListBody('s2', []))
      ..on('DELETE', '/api/sessions/s1', {'ok': true})
      ..on('POST', '/api/sessions/s2/archive', {'ok': true});
    attention = AttentionNotifier(
      service: null,
      settings: null,
      onOpen: (_) {},
    );
  });

  tearDown(() => attention.dispose());

  Future<ChatController> controller() async {
    final chat = ChatController(
      repository: HermesChatRepository(server.client().raw),
      transport: FakeChatTransport(),
      attention: attention,
      report: (_) {},
      canShowQueues: () => true,
      draftDelete: (thread, profile) async {
        deletedDrafts.add((thread.id, profile));
      },
    );
    addTearDown(chat.dispose);
    await chat.loadThreads('work');
    return chat;
  }

  test('deleting a chat deletes its stored draft', () async {
    final chat = await controller();
    chat.select('s1');
    await pumpEventQueue();
    await chat.housekeeping!.delete(chat.selectedThread!);
    await pumpEventQueue();
    expect(deletedDrafts, [('s1', 'work')]);
  });

  test('archiving a chat keeps its stored draft', () async {
    final chat = await controller();
    chat.select('s2');
    await pumpEventQueue();
    await chat.housekeeping!.archive(chat.selectedThread!);
    await pumpEventQueue();
    expect(deletedDrafts, isEmpty);
  });

  test('a failed draft delete does not undo the deleted chat', () async {
    final chat = ChatController(
      repository: HermesChatRepository(server.client().raw),
      transport: FakeChatTransport(),
      attention: attention,
      report: (_) {},
      draftDelete: (thread, profile) async {
        deletedQueues.add(thread.id);
        throw StateError('draft store gone');
      },
    );
    addTearDown(chat.dispose);
    await chat.loadThreads('work');
    chat.select('s1');
    await pumpEventQueue();
    await chat.housekeeping!.delete(chat.selectedThread!);
    await pumpEventQueue();
    expect(deletedQueues, ['s1']);
    expect(chat.threads.map((thread) => thread.id), isNot(contains('s1')));
  });
}
