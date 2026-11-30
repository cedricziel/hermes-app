import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/app_lock/app_lock_controller.dart';
import 'package:hermes_app/src/auth/auth_controller.dart'
    show HermesConnectionState;
import 'package:hermes_app/src/chat/drafts/draft_persistence.dart';
import 'package:hermes_app/src/chat/drafts/draft_scope.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/fake_device_authenticator.dart';
import '../../support/fake_draft_store.dart';
import '../../support/fake_session_auth.dart';

class _ThrowingStore extends FakeDraftStore {
  @override
  Future<String?> read(DraftScope scope) async => throw StateError('broken');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeSessionAuth auth;
  late AppLockController lock;
  late FakeDraftStore store;
  late DraftPersistence persistence;

  setUp(() async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    auth = FakeSessionAuth();
    lock = AppLockController(authenticator: FakeDeviceAuthenticator());
    store = FakeDraftStore();
    persistence = DraftPersistence(
      auth: auth,
      lock: lock,
      factory: () async => store,
    );
  });

  tearDown(() {
    persistence.dispose();
    lock.dispose();
    auth.dispose();
  });

  test(
    'no scope until the app has unlocked and the session is ready',
    () async {
      expect(persistence.visible, false);
      expect(persistence.scopeFor('stored', 'work'), isNull);
      await lock.load();
      expect(persistence.visible, true);
      final scope = persistence.scopeFor('stored', 'work');
      expect(scope, isNotNull);
      expect(scope!.conversationId, 'stored');
      expect(scope.profile, 'work');
      expect(scope.serverKey, testSessionOwner.server);
      expect(scope.accountKey, isNot(contains('owner')));
      expect(persistence.scopeFor('stored', null), isNull);
      expect(persistence.scopeFor('stored', '  '), isNull);
      expect(persistence.scopeFor(null, 'work'), isNull);
      auth.allowed = false;
      expect(persistence.scopeFor('stored', 'work'), isNull);
      auth.allowed = true;
      auth.currentState = HermesConnectionState.needsLogin;
      expect(persistence.scopeFor('stored', 'work'), isNull);
      auth.currentState = HermesConnectionState.ready;
      expect(persistence.scopeFor('stored', 'work'), isNotNull);
    },
  );

  test('a covered app reads no draft', () async {
    await lock.load();
    final scope = persistence.scopeFor('stored', 'work')!;
    await store.write(scope, 'secret draft');
    expect(await persistence.read(scope), 'secret draft');
    await lock.setEnabled(true);
    lock.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(persistence.visible, false);
    expect(persistence.scopeFor('stored', 'work'), isNull);
    expect(await persistence.read(scope), isNull);
    lock.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await lock.unlock();
    expect(await persistence.read(scope), 'secret draft');
  });

  test('a read that cannot be answered is no draft and no crash', () async {
    await lock.load();
    final broken = DraftPersistence(
      auth: auth,
      lock: lock,
      factory: () async => _ThrowingStore(),
    );
    addTearDown(broken.dispose);
    final scope = broken.scopeFor('stored', 'work')!;
    expect(await broken.read(scope), isNull);
  });

  test('an explicit sign-out deletes the account drafts', () async {
    await lock.load();
    persistence.start();
    final scope = persistence.scopeFor('stored', 'work')!;
    await store.write(scope, 'mine');
    auth.depart();
    await pumpEventQueue();
    expect(store.calls, contains('deleteAccount'));
    expect(store.values, isEmpty);
  });

  test('a sign-out with the server gone deletes its drafts', () async {
    await lock.load();
    persistence.start();
    final scope = persistence.scopeFor('stored', 'work')!;
    await store.write(scope, 'mine');
    auth.server = null;
    auth.depart();
    await pumpEventQueue();
    expect(store.calls, contains('deleteServer'));
    expect(store.values, isEmpty);
  });

  test('a session expiry keeps the draft', () async {
    await lock.load();
    persistence.start();
    final scope = persistence.scopeFor('stored', 'work')!;
    await store.write(scope, 'mine');
    auth.expire();
    await pumpEventQueue();
    expect(store.calls, isNot(contains('deleteAccount')));
    expect(store.calls, isNot(contains('deleteServer')));
    expect(store.values[scope], 'mine');
  });

  test('a write in flight at sign-out cannot put the draft back', () async {
    await lock.load();
    persistence.start();
    final scope = persistence.scopeFor('stored', 'work')!;
    final release = Completer<void>();
    store.holdWrite = (_) => release.future;
    final writing = persistence.write(scope, 'mine');
    await pumpEventQueue();
    expect(store.calls, ['write']);
    auth.depart();
    await pumpEventQueue();
    release.complete();
    await writing;
    await pumpEventQueue();
    expect(store.values, isEmpty);
    expect(
      store.calls.indexOf('deleteAccount'),
      greaterThan(store.calls.indexOf('write')),
    );
  });

  test('a write for a signed-out scope stores nothing', () async {
    await lock.load();
    persistence.start();
    final scope = persistence.scopeFor('stored', 'work')!;
    auth.depart();
    await pumpEventQueue();
    await persistence.write(scope, 'late');
    expect(store.values, isEmpty);
  });

  test('a write for another account stores nothing', () async {
    await lock.load();
    final scope = persistence.scopeFor('stored', 'work')!;
    final other = DraftScope(
      serverKey: scope.serverKey,
      accountKey: 'someone-else',
      profile: scope.profile,
      conversationId: scope.conversationId,
    );
    await persistence.write(other, 'not mine');
    expect(store.values, isEmpty);
  });

  test('a draft written while the app is locked still lands', () async {
    await lock.load();
    final scope = persistence.scopeFor('stored', 'work')!;
    await lock.setEnabled(true);
    lock.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(persistence.visible, false);
    await persistence.write(scope, 'typed before the lock');
    expect(store.values[scope], 'typed before the lock');
  });

  test('a store that cannot be opened answers no draft', () async {
    await lock.load();
    final broken = DraftPersistence(
      auth: auth,
      lock: lock,
      factory: () async => throw StateError('no directory'),
    );
    addTearDown(broken.dispose);
    final scope = broken.scopeFor('stored', 'work')!;
    expect(await broken.read(scope), isNull);
    await broken.delete(scope);
  });
}
