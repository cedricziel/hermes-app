import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/drafts/draft_autosave.dart';
import 'package:hermes_app/src/chat/drafts/draft_scope.dart';
import 'package:hermes_app/src/chat/drafts/draft_store.dart';

import '../../support/fake_draft_store.dart';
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

const debounce = Duration(milliseconds: 20);

void main() {
  late FakeDraftStore store;
  late RecordedEvents events;
  late DraftAutosave autosave;

  setUp(() {
    store = FakeDraftStore();
    events = RecordedEvents();
    autosave = DraftAutosave(
      write: store.write,
      forget: store.delete,
      debounce: debounce,
      events: events.call,
    );
  });

  tearDown(() => autosave.close());

  Future<void> waitOutDebounce() => Future<void>.delayed(debounce * 3);

  test('typing is coalesced into one write of the last text', () async {
    autosave.changed(scope, 'a');
    autosave.changed(scope, 'ab');
    autosave.changed(scope, 'abc');
    expect(store.written, isEmpty);
    await waitOutDebounce();
    await autosave.settle();
    expect(store.written, ['abc']);
    expect(store.values[scope], 'abc');
  });

  test('the same text is not written twice', () async {
    autosave.changed(scope, 'hello');
    await waitOutDebounce();
    await autosave.settle();
    autosave.changed(scope, 'hello');
    await waitOutDebounce();
    await autosave.settle();
    expect(store.written, ['hello']);
  });

  test('flush writes what waited without the debounce', () async {
    autosave.changed(scope, 'waited');
    await autosave.flush();
    expect(store.written, ['waited']);
  });

  test('a chat with no scope of its own writes nothing', () async {
    autosave.changed(null, 'nowhere');
    await waitOutDebounce();
    await autosave.settle();
    expect(store.calls, isEmpty);
  });

  test('empty text clears the draft after the queued writes', () async {
    autosave.changed(scope, 'typed');
    autosave.changed(scope, '');
    await waitOutDebounce();
    await autosave.settle();
    expect(store.values[scope], isNull);
    expect(store.calls, ['delete']);
  });

  test('a write queued before a clear does not land after it', () async {
    autosave.changed(scope, 'typed');
    await autosave.flush();
    await autosave.clear(scope);
    await autosave.settle();
    expect(store.values[scope], isNull);
  });

  test('a clear followed by typing stores the new text', () async {
    await autosave.clear(scope);
    autosave.changed(scope, 'again');
    await waitOutDebounce();
    await autosave.settle();
    expect(store.values[scope], 'again');
  });

  test('text over the cap is not stored and keeps the last draft', () async {
    autosave.changed(scope, 'fits');
    await waitOutDebounce();
    await autosave.settle();
    autosave.changed(scope, 'a' * (kMaxDraftCharacters + 1));
    await waitOutDebounce();
    await autosave.settle();
    expect(store.written, ['fits']);
    expect(store.values[scope], 'fits');
  });

  test('a failed write is reported and does not throw', () async {
    store.failWrite = StateError('disk gone');
    autosave.changed(scope, 'typed');
    await expectLater(waitOutDebounce(), completes);
    await autosave.settle();
    expect(store.values, isEmpty);
    expect(events.named('chat.draft.storage_failed'), [
      {
        'operation': 'write',
        'reason': 'unavailable',
        'error.type': 'StateError',
      },
    ]);
    // A later change still saves, so the composer is not blocked.
    store.failWrite = null;
    autosave.changed(scope, 'typed again');
    await waitOutDebounce();
    await autosave.settle();
    expect(store.values[scope], 'typed again');
  });

  test('closing drops what waited and starts nothing', () async {
    autosave.changed(scope, 'dropped');
    autosave.close();
    await waitOutDebounce();
    await autosave.settle();
    expect(store.calls, isEmpty);
    autosave.changed(scope, 'after close');
    await waitOutDebounce();
    await autosave.settle();
    expect(store.calls, isEmpty);
  });

  test('cancel drops what waited and leaves the autosave usable', () async {
    autosave.changed(scope, 'dropped');
    autosave.cancel();
    await waitOutDebounce();
    await autosave.settle();
    expect(store.calls, isEmpty);
    autosave.changed(scope, 'kept');
    await waitOutDebounce();
    await autosave.settle();
    expect(store.values[scope], 'kept');
  });

  test('two chats keep their own drafts', () async {
    autosave.changed(scope, 'mine');
    await autosave.flush();
    autosave.changed(otherChat, 'theirs');
    await autosave.flush();
    expect(store.values[scope], 'mine');
    expect(store.values[otherChat], 'theirs');
  });

  test('a programming error reaches the crash reporter', () async {
    store.failWrite = ArgumentError('bug');
    final reported = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    FlutterError.onError = reported.add;
    try {
      autosave.changed(scope, 'typed');
      await waitOutDebounce();
      await autosave.settle();
    } finally {
      FlutterError.onError = previous;
    }
    expect(reported, isNotEmpty);
  });
}
