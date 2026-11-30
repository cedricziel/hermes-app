import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/chat_controller.dart';
import 'package:hermes_app/src/chat/hermes_chat_repository.dart';
import 'package:hermes_app/src/notifications/attention_notifier.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/fake_hermes_server.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('the palette searches on its own and leaves the sidebar alone', (
    tester,
  ) async {
    final server = FakeHermesServer()
      ..on('GET', '/api/sessions/search', {
        'results': [
          {
            'id': 's1',
            'title': 'Release notes',
            'snippet': 'the release',
            'updated_at': 1,
          },
        ],
      });
    final attention = AttentionNotifier(
      service: null,
      settings: null,
      onOpen: (_) {},
    );
    final chat = ChatController(
      repository: HermesChatRepository(server.client().raw),
      attention: attention,
      report: (_) {},
    );
    addTearDown(chat.dispose);

    expect(chat.search, isNotNull);
    expect(chat.paletteSearch, isNotNull);
    expect(identical(chat.search, chat.paletteSearch), isFalse);

    chat.paletteSearch!.update('rel');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();

    expect(chat.paletteSearch!.hits.single.title, 'Release notes');
    expect(chat.search!.query, isEmpty);
    expect(chat.search!.hits, isEmpty);
    expect(server.requestsTo('GET', '/api/sessions/search'), hasLength(1));
  });

  testWidgets('without a repository neither search exists', (tester) async {
    final chat = ChatController(
      attention: AttentionNotifier(
        service: null,
        settings: null,
        onOpen: (_) {},
      ),
      report: (_) {},
    );
    addTearDown(chat.dispose);
    expect(chat.search, isNull);
    expect(chat.paletteSearch, isNull);
  });
}
