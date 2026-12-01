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

  Future<PromptLibraryScope> seedLibrary(FakeSessionAuth auth) async {
    final scope = PromptLibraryScope(
      serverKey: auth.baseUrl!,
      accountKey: windowSessionOwnerKey(auth)!,
    );
    final seeded = PromptLibraryStore(scope: scope);
    await seeded.load();
    await seeded.create(title: 'Alice private', body: 'Body');
    seeded.dispose();
    return scope;
  }

  Future<void> waitForDeletion(WidgetTester tester, String key) async {
    await tester.runAsync(() async {
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (await SharedPreferencesAsync().getString(key) != null) {
        if (DateTime.now().isAfter(deadline)) {
          throw TestFailure(
            'timed out waiting for the prompt library to be deleted',
          );
        }
        await Future<void>.delayed(Duration.zero);
      }
    });
    expect(await SharedPreferencesAsync().getString(key), isNull);
  }

  testWidgets('a disposed chat screen stops listening to auth', (tester) async {
    final auth = FakeSessionAuth();
    addTearDown(auth.dispose);
    await pumpChatScreen(
      tester,
      providers: [ChangeNotifierProvider<AuthController>.value(value: auth)],
    );
    expect(auth.anyListeners, isTrue);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    expect(auth.anyListeners, isFalse);
    auth.depart();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a session expiry keeps the scoped prompts', (tester) async {
    final auth = FakeSessionAuth();
    addTearDown(auth.dispose);
    await pumpChatScreen(
      tester,
      providers: [ChangeNotifierProvider<AuthController>.value(value: auth)],
    );
    final scope = await seedLibrary(auth);
    final key = scope.storageKey;

    auth.expire();
    await tester.pumpAndSettle();
    await tester.runAsync(() async {});
    expect(await SharedPreferencesAsync().getString(key), isNotNull);

    auth.recover();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('composer-prompt-library')));
    await tester.pumpAndSettle();
    expect(find.text('Alice private'), findsOneWidget);
  });

  testWidgets('an owner that becomes unknown deletes the prompts', (
    tester,
  ) async {
    final auth = FakeSessionAuth();
    addTearDown(auth.dispose);
    await pumpChatScreen(
      tester,
      providers: [ChangeNotifierProvider<AuthController>.value(value: auth)],
    );
    final key = (await seedLibrary(auth)).storageKey;

    auth.allowed = false;
    auth.notifyListeners();
    await tester.pumpAndSettle();

    await waitForDeletion(tester, key);
  });

  testWidgets('a sign-out event deletes the prompts', (tester) async {
    final auth = FakeSessionAuth();
    addTearDown(auth.dispose);
    await pumpChatScreen(
      tester,
      providers: [ChangeNotifierProvider<AuthController>.value(value: auth)],
    );
    final key = (await seedLibrary(auth)).storageKey;

    auth.departures.add(null);
    await tester.pumpAndSettle();

    await waitForDeletion(tester, key);
  });
}
