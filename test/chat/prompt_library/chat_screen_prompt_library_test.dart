import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/auth/auth_controller.dart';
import 'package:hermes_app/src/windows/conversation_windows.dart'
    show windowSessionOwnerKey;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hermes_app/src/chat/prompt_library/prompt_library_scope.dart';
import 'package:hermes_app/src/chat/prompt_library/prompt_library_store.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/fake_chat_transport.dart';
import '../../support/fake_session_auth.dart';
import '../../support/pump_chat.dart';
import '../../support/wait_until.dart';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('the chat composer opens the library and a prompt goes into it', (
    tester,
  ) async {
    final store = PromptLibraryStore(
      scope: const PromptLibraryScope(
        serverKey: 'https://hermes.example',
        accountKey: 'alice',
      ),
    );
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

  testWidgets('signing out deletes the prompts of that account', (
    tester,
  ) async {
    final auth = FakeSessionAuth();
    addTearDown(auth.dispose);
    await pumpChatScreen(
      tester,
      providers: [ChangeNotifierProvider<AuthController>.value(value: auth)],
    );
    final scope = PromptLibraryScope(
      serverKey: auth.baseUrl,
      accountKey: windowSessionOwnerKey(auth)!,
    );
    final seeded = PromptLibraryStore(scope: scope);
    addTearDown(seeded.dispose);
    await seeded.load();
    await seeded.create(title: 'Alice private', body: 'Body');
    final key = scope.storageKey;
    expect(await SharedPreferencesAsync().getString(key), isNotNull);

    await tester.tap(find.byKey(const Key('composer-prompt-library')));
    await tester.pumpAndSettle();
    expect(find.text('Alice private'), findsOneWidget);

    auth.depart();
    await tester.pumpAndSettle();

    var removed = false;
    unawaited(() async {
      while (!removed) {
        if (await SharedPreferencesAsync().getString(key) == null) {
          removed = true;
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }());
    await waitUntil(
      tester,
      () => removed,
      reason: 'the prompt library to be deleted',
    );
    expect(await SharedPreferencesAsync().getString(key), isNull);
  });
}
