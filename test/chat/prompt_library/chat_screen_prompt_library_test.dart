import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/prompt_library/prompt_library_store.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/fake_chat_transport.dart';
import '../../support/pump_chat.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('the chat composer opens the library and a prompt goes into it', (
    tester,
  ) async {
    final store = PromptLibraryStore();
    addTearDown(store.dispose);
    await store.load();
    await store.create(title: 'Review', body: 'Check the diff');

    final transport = FakeChatTransport();
    await pumpChatScreen(tester, promptLibrary: store, transport: transport);
    expect(find.byKey(const Key('composer-prompt-library')), findsOneWidget);

    await tester.enterText(composerField, 'First line');
    await tester.pump();

    await tester.tap(find.byKey(const Key('composer-prompt-library')));
    await tester.pumpAndSettle();
    expect(find.text('Prompt library'), findsOneWidget);

    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();

    expect(find.text('Prompt library'), findsNothing);
    final field = tester.widget<EditableText>(composerField);
    expect(field.controller.text, 'First line\n\nCheck the diff');
    expect(store.count, 1);
    expect(transport.sends, isEmpty);
  });
}
