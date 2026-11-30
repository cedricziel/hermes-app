import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/drafts/draft_scope.dart';
import 'package:hermes_app/src/chat/drafts/draft_store.dart';
import 'package:hermes_app/src/chat/drafts/durable_draft_store.dart';

import '../../support/fake_draft_keys.dart';
import '../../support/recorded_events.dart';

const scope = DraftScope(
  serverKey: 'https://hermes.test',
  accountKey: 'account',
  profile: 'work',
  conversationId: 'session',
);

const otherChat = DraftScope(
  serverKey: 'https://hermes.test',
  accountKey: 'account',
  profile: 'work',
  conversationId: 'another',
);

const otherProfile = DraftScope(
  serverKey: 'https://hermes.test',
  accountKey: 'account',
  profile: 'personal',
  conversationId: 'session',
);

const otherAccount = DraftScope(
  serverKey: 'https://hermes.test',
  accountKey: 'other-account',
  profile: 'work',
  conversationId: 'session',
);

const otherServer = DraftScope(
  serverKey: 'https://other.test',
  accountKey: 'account',
  profile: 'work',
  conversationId: 'session',
);

void main() {
  late Directory directory;
  late FakeDraftKeys keys;
  late RecordedEvents events;
  DurableDraftStore store() =>
      DurableDraftStore(directory: directory, keys: keys, events: events.call);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('draft-store-test-');
    keys = FakeDraftKeys();
    events = RecordedEvents();
  });

  tearDown(() async {
    await DurableDraftStore.settle(directory);
    await directory.delete(recursive: true);
  });

  test('a draft survives a fresh store instance', () async {
    await store().write(scope, 'summarise the migration notes');
    expect(await store().read(scope), 'summarise the migration notes');
  });

  test('another chat, profile, account or server has no draft', () async {
    await store().write(scope, 'mine');
    expect(await store().read(otherChat), isNull);
    expect(await store().read(otherProfile), isNull);
    expect(await store().read(otherAccount), isNull);
    expect(await store().read(otherServer), isNull);
  });

  test('the row on disk holds no text and no scope values', () async {
    await store().write(scope, 'a private sentence');
    final rows = (await directory.list(recursive: true).toList())
        .whereType<File>()
        .where((file) => file.path.endsWith('draft.rec'))
        .toList();
    expect(rows, hasLength(1));
    expect(rows.single.readAsBytesSync().any((_) => true), isTrue);
    expect(
      utf8.decode(rows.single.readAsBytesSync(), allowMalformed: true),
      isNot(contains('a private sentence')),
    );
    expect(rows.single.path, isNot(contains('session')));
    expect(rows.single.path, isNot(contains('work')));
    expect(rows.single.path, isNot(contains('account')));
    expect(rows.single.path, isNot(contains('hermes')));
  });

  test('a row moved to another chat does not decrypt', () async {
    await store().write(scope, 'mine');
    final row = (await directory.list(recursive: true).toList())
        .whereType<File>()
        .firstWhere((file) => file.path.endsWith('draft.rec'));
    await store().write(otherChat, 'theirs');
    final target = (await directory.list(recursive: true).toList())
        .whereType<File>()
        .lastWhere(
          (file) => file.path.endsWith('draft.rec') && file.path != row.path,
        );
    await target.writeAsBytes(await row.readAsBytes());
    expect(await store().read(otherChat), isNull);
    expect(
      events.named('chat.draft.storage_failed').map((e) => e['reason']),
      contains('corrupt_row'),
    );
  });

  test('a truncated row reads as no draft', () async {
    await store().write(scope, 'mine');
    final row = (await directory.list(recursive: true).toList())
        .whereType<File>()
        .firstWhere((file) => file.path.endsWith('draft.rec'));
    final bytes = await row.readAsBytes();
    await row.writeAsBytes(bytes.sublist(0, bytes.length - 4));
    expect(await store().read(scope), isNull);
    expect(events.named('chat.draft.storage_failed'), isNotEmpty);
  });

  test('an invalid key reads as no draft instead of guessing', () async {
    await store().write(scope, 'mine');
    final account = keys.values.keys.single;
    keys.values[account] = [1, 2, 3];
    expect(await store().read(scope), isNull);
    expect(
      events.named('chat.draft.storage_failed').map((e) => e['reason']),
      contains('invalid_key'),
    );
    await store().write(scope, 'made again');
    expect(await store().read(scope), 'made again');
  });

  test('a lost key starts the account over with a fresh key', () async {
    await store().write(scope, 'before the key was lost');
    await store().write(otherChat, 'also unreadable');
    keys.values.clear();
    expect(await store().read(scope), isNull);
    await store().write(scope, 'after');
    expect(await store().read(scope), 'after');
    expect(await store().read(otherChat), isNull);
    expect(keys.values, hasLength(1));
    final rows = (await directory.list(recursive: true).toList())
        .whereType<File>()
        .where((file) => file.path.endsWith('draft.rec'))
        .toList();
    expect(rows, hasLength(1));
    expect(await store().read(scope), 'after');
  });

  test('20,000 characters store and 20,001 do not', () async {
    final fits = 'a' * 20000;
    await store().write(scope, fits);
    expect(await store().read(scope), fits);
    await expectLater(
      store().write(scope, 'a' * 20001),
      throwsA(
        isA<DraftStorageException>().having(
          (e) => e.reason,
          'reason',
          'text_too_long',
        ),
      ),
    );
    expect(await store().read(scope), fits);
  });

  test('the 51st chat evicts the least recently written draft', () async {
    for (var i = 0; i < 50; i++) {
      await store().write(
        DraftScope(
          serverKey: scope.serverKey,
          accountKey: scope.accountKey,
          profile: scope.profile,
          conversationId: 'chat-$i',
        ),
        'draft $i',
      );
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    final last = DraftScope(
      serverKey: scope.serverKey,
      accountKey: scope.accountKey,
      profile: scope.profile,
      conversationId: 'chat-50',
    );
    await store().write(last, 'draft 50');
    final rows = (await directory.list(recursive: true).toList())
        .whereType<File>()
        .where((file) => file.path.endsWith('draft.rec'))
        .toList();
    expect(rows, hasLength(kMaxStoredDrafts));
    // The row check must not depend on the platform's separator: a listing on
    // Windows hands back `C:\...\draft.rec`, so a check for `/draft.rec`
    // would find no row there, keep the count at zero and never evict.
    final row = rows.first.path;
    expect(DurableDraftStore.isDraftRowPath(row), isTrue);
    expect(
      DurableDraftStore.isDraftRowPath(r'C:\Users\me\DurableQueues\draft.rec'),
      isTrue,
    );
    expect(
      DurableDraftStore.isDraftRowPath(r'C:\Users\me\draft.rec.tmp'),
      isFalse,
    );
    expect(DurableDraftStore.isDraftRowPath('draft.rec'), isTrue);
    expect(await store().read(last), 'draft 50');
    final remaining = <String?>[];
    for (var i = 0; i < 50; i++) {
      remaining.add(
        await store().read(
          DraftScope(
            serverKey: scope.serverKey,
            accountKey: scope.accountKey,
            profile: scope.profile,
            conversationId: 'chat-$i',
          ),
        ),
      );
    }
    expect(remaining, hasLength(50));
    expect(remaining.whereType<String>(), hasLength(49));
    expect(remaining.first, isNull);
  });

  test('writing empty text forgets the draft', () async {
    await store().write(scope, 'mine');
    await store().write(scope, '');
    expect(await store().read(scope), isNull);
    final rows = (await directory.list(recursive: true).toList())
        .whereType<File>()
        .where((file) => file.path.endsWith('draft.rec'))
        .toList();
    expect(rows, isEmpty);
  });

  test('deleting one chat leaves the others and the key', () async {
    await store().write(scope, 'mine');
    await store().write(otherChat, 'theirs');
    await store().delete(scope);
    expect(await store().read(scope), isNull);
    expect(await store().read(otherChat), 'theirs');
    expect(keys.values, isNotEmpty);
  });

  test('deleting an account removes its rows and its key only', () async {
    await store().write(scope, 'mine');
    await store().write(otherChat, 'theirs');
    await store().write(otherAccount, 'another account');
    await store().deleteAccount(scope);
    expect(await store().read(scope), isNull);
    expect(await store().read(otherChat), isNull);
    expect(await store().read(otherAccount), 'another account');
    expect(keys.values, hasLength(1));
  });

  test('deleting a server removes every account under it only', () async {
    await store().write(scope, 'mine');
    await store().write(otherAccount, 'another account');
    await store().write(otherServer, 'other server');
    await store().deleteServer(scope.serverKey);
    expect(await store().read(scope), isNull);
    expect(await store().read(otherAccount), isNull);
    expect(await store().read(otherServer), 'other server');
    expect(keys.values, hasLength(1));
  });

  test('writes and deletes land in the order they were asked for', () async {
    unawaited(store().write(scope, 'first'));
    unawaited(store().write(scope, 'second'));
    await DurableDraftStore.settle(directory);
    expect(await store().read(scope), 'second');

    unawaited(store().write(scope, 'third'));
    unawaited(store().delete(scope));
    await DurableDraftStore.settle(directory);
    expect(await store().read(scope), isNull);
  });

  test('a corrupt row does not stop the next read', () async {
    await store().write(scope, 'mine');
    final row = (await directory.list(recursive: true).toList())
        .whereType<File>()
        .firstWhere((file) => file.path.endsWith('draft.rec'));
    await row.writeAsString('not a sealed box');
    expect(await store().read(scope), isNull);
    await store().write(scope, 'recovered');
    expect(await store().read(scope), 'recovered');
  });
}
