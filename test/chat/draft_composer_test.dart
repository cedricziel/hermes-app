import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/app_lock/app_lock_controller.dart';
import 'package:hermes_app/src/auth/auth_controller.dart';
import 'package:hermes_app/src/chat/drafts/draft_persistence.dart';
import 'package:hermes_app/src/chat/drafts/draft_scope.dart';
import 'package:hermes_app/src/chat/chat_transport.dart' show ThreadBound;
import 'package:hermes_app/src/chat/drafts/draft_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/fake_chat_transport.dart';
import '../support/fake_device_authenticator.dart';
import '../support/fake_draft_store.dart';
import '../support/fake_hermes_server.dart';
import '../support/pump_chat.dart';
import '../support/tooltip_finder.dart';

/// A draft store the screen can reach without a connection: the scope is
/// built from the owner alone, and visibility follows the real App Lock.
class _Drafts extends DraftPersistence {
  _Drafts(this.store, this._appLock)
    : super(auth: AuthController(), lock: _appLock, factory: () async => store);

  final DraftStore store;
  final AppLockController _appLock;

  @override
  bool get visible => !_appLock.covered;

  @override
  bool get allowed => visible;

  @override
  Future<void> write(DraftScope? scope, String text) async {
    if (scope != null) await store.write(scope, text);
  }

  @override
  DraftScope? scopeFor(String? conversationId, String? profile) =>
      !visible || conversationId == null || profile == null
      ? null
      : DraftScope(
          serverKey: 'server',
          accountKey: 'account',
          profile: profile,
          conversationId: conversationId,
        );

  @override
  void dispose() {
    super.dispose();
    auth.dispose();
  }
}

DraftScope scopeOf(String chatId) => DraftScope(
  serverKey: 'server',
  accountKey: 'account',
  profile: 'default',
  conversationId: chatId,
);

FakeHermesServer _server() => FakeHermesServer()
  ..on('GET', '/api/profiles/active', activeProfileBody(active: 'default'))
  ..on(
    'GET',
    '/api/sessions',
    sessionListBody([
      sessionRow(id: 'alpha', title: 'Alpha'),
      sessionRow(id: 'beta', title: 'Beta'),
    ]),
  )
  ..on('GET', '/api/sessions/alpha/messages', messageListBody('alpha', []))
  ..on('GET', '/api/sessions/beta/messages', messageListBody('beta', []))
  ..on(
    'GET',
    '/api/sessions/session-1/messages',
    messageListBody('session-1', []),
  )
  ..on('DELETE', '/api/sessions/alpha', {'ok': true})
  ..on('DELETE', '/api/sessions/beta', {'ok': true});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeDraftStore store;
  late AppLockController lock;
  late FakeChatTransport transport;

  setUp(() async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    store = FakeDraftStore();
    lock = AppLockController(authenticator: FakeDeviceAuthenticator());
    await lock.load();
    transport = FakeChatTransport();
  });

  tearDown(() => lock.dispose());

  Future<_Drafts> pump(
    WidgetTester tester, {
    Size size = const Size(1400, 900),
  }) async {
    final drafts = _Drafts(store, lock);
    addTearDown(drafts.dispose);
    await pumpChatScreen(
      tester,
      server: _server(),
      withProfiles: true,
      transport: transport,
      size: size,
      providers: [
        ChangeNotifierProvider<AppLockController>.value(value: lock),
        ChangeNotifierProvider<DraftPersistence>.value(value: drafts),
      ],
    );
    return drafts;
  }

  String composerText(WidgetTester tester) =>
      tester.widget<EditableText>(composerField).controller.text;

  Future<void> typeAndStore(WidgetTester tester, String text) async {
    await tester.enterText(composerField, text);
    await tester.pump();
    // Let the debounce fire and the write land.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
  }

  testWidgets('a typed draft comes back in a new screen', (tester) async {
    await pump(tester);
    await openThread(tester, 'Alpha');
    await typeAndStore(tester, 'summarise the migration notes');
    expect(store.values[scopeOf('alpha')], 'summarise the migration notes');

    await tester.pumpWidget(const SizedBox());
    await pump(tester);
    await openThread(tester, 'Alpha');
    await tester.pump();
    expect(composerText(tester), 'summarise the migration notes');
  });

  testWidgets('one chat never gets another chat draft', (tester) async {
    await pump(tester);
    await openThread(tester, 'Alpha');
    await typeAndStore(tester, 'only for alpha');

    await tester.pumpWidget(const SizedBox());
    await pump(tester);
    await openThread(tester, 'Beta');
    await tester.pump();
    expect(composerText(tester), isEmpty);

    await openThread(tester, 'Alpha');
    await tester.pump();
    expect(composerText(tester), 'only for alpha');
  });

  testWidgets('switching chats keeps the draft for the chat it left', (
    tester,
  ) async {
    await pump(tester);
    await openThread(tester, 'Alpha');
    await typeAndStore(tester, 'only for alpha');
    expect(store.values[scopeOf('alpha')], 'only for alpha');

    await openThread(tester, 'Beta');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    expect(composerText(tester), isEmpty);
    expect(store.values[scopeOf('alpha')], 'only for alpha');
    expect(store.values.containsKey(scopeOf('beta')), isFalse);
  });

  testWidgets('a read for the chat that was left lands in no other chat', (
    tester,
  ) async {
    store.values[scopeOf('alpha')] = 'alpha draft';
    final release = Completer<void>();
    store.holdRead = (scope) =>
        scope.conversationId == 'alpha' ? release.future : Future.value();
    await pump(tester);
    await openThread(tester, 'Alpha', settle: false);
    await tester.pump();
    await openThread(tester, 'Beta', settle: false);
    await tester.pump();
    release.complete();
    await tester.pump();
    await tester.pump();

    expect(composerText(tester), isEmpty);
    expect(store.values[scopeOf('alpha')], 'alpha draft');
  });

  testWidgets('deleting a chat removes its stored draft', (tester) async {
    await pump(tester);
    await openThread(tester, 'Alpha');
    await typeAndStore(tester, 'goes with the chat');
    expect(store.values[scopeOf('alpha')], 'goes with the chat');

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('thread-alpha')),
        matching: find.tooltip('Chat actions'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Delete'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    expect(store.values[scopeOf('alpha')], isNull);
  });

  testWidgets('a new chat keeps its words when the server names it', (
    tester,
  ) async {
    await pump(tester);
    await tester.enterText(composerField, 'first');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.arrow_upward));
    await tester.pump();
    expect(transport.sends, hasLength(1));

    await tester.enterText(composerField, 'next thought');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(
      store.values.values,
      contains('next thought'),
      reason:
          'the new chat stores under the id it has before the server names it',
    );

    transport.sends.single.emit(const ThreadBound('session-1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    expect(store.values[scopeOf('session-1')], 'next thought');
    expect(store.values.keys.map((scope) => scope.conversationId), [
      'session-1',
    ], reason: 'the id the server replaced holds no row any more');
  });

  testWidgets('a read that lands after typing does not overwrite it', (
    tester,
  ) async {
    store.values[scopeOf('alpha')] = 'stored draft';
    final release = Completer<void>();
    store.holdRead = (scope) =>
        scope.conversationId == 'alpha' ? release.future : Future.value();
    await pump(tester);
    await openThread(tester, 'Alpha', settle: false);
    await tester.pump();
    await tester.enterText(composerField, 'typed by me');
    await tester.pump();
    release.complete();
    await tester.pump();
    await tester.pump();
    expect(composerText(tester), 'typed by me');
  });

  testWidgets('a restore never sends', (tester) async {
    store.values[scopeOf('alpha')] = 'stored draft';
    await pump(tester);
    await openThread(tester, 'Alpha');
    await tester.pump();
    expect(composerText(tester), 'stored draft');
    expect(transport.sends, isEmpty);
    expect(store.values[scopeOf('alpha')], 'stored draft');
  });

  testWidgets('an accepted send clears the stored draft', (tester) async {
    await pump(tester);
    await openThread(tester, 'Alpha');
    await typeAndStore(tester, 'send me');
    expect(store.values[scopeOf('alpha')], 'send me');
    await tester.tap(find.byIcon(Icons.arrow_upward));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(transport.sends, hasLength(1));
    expect(composerText(tester), isEmpty);
    expect(store.values[scopeOf('alpha')], isNull);
  });

  testWidgets('App Lock shows no draft until it lifts', (tester) async {
    store.values[scopeOf('alpha')] = 'under lock';
    final locked = AppLockController(authenticator: FakeDeviceAuthenticator());
    addTearDown(locked.dispose);
    final drafts = _Drafts(store, locked);
    addTearDown(drafts.dispose);
    await pumpChatScreen(
      tester,
      server: _server(),
      withProfiles: true,
      transport: transport,
      providers: [
        ChangeNotifierProvider<AppLockController>.value(value: locked),
        ChangeNotifierProvider<DraftPersistence>.value(value: drafts),
      ],
    );
    await openThread(tester, 'Alpha');
    await tester.pump();
    expect(composerText(tester), isEmpty);

    await tester.runAsync(locked.load);
    await tester.pump();
    await tester.pump();
    expect(composerText(tester), 'under lock');
  });

  testWidgets('a phone-width composer still restores its draft', (
    tester,
  ) async {
    await pump(tester, size: const Size(320, 640));
    await openThread(tester, 'Alpha');
    await typeAndStore(tester, 'on a phone');
    await tester.pumpWidget(const SizedBox());
    await pump(tester, size: const Size(320, 640));
    await openThread(tester, 'Alpha');
    await tester.pump();
    expect(composerText(tester), 'on a phone');
    expect(tester.takeException(), isNull);
  });
}
