import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:characters/characters.dart';
import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/prompt_library/prompt_library_scope.dart';
import 'package:hermes_app/src/chat/prompt_library/prompt_library_store.dart';
import 'package:hermes_app/src/chat/prompt_library/saved_prompt.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _WriteSwitch {
  _WriteSwitch(this.fail);

  bool fail;
}

/// A store whose writes fail while [fail] is true.
class _FailingWritePrefs extends SharedPreferencesAsync {
  _FailingWritePrefs({bool fail = true}) : _switch = _WriteSwitch(fail);

  final _WriteSwitch _switch;

  bool get fail => _switch.fail;
  set fail(bool value) => _switch.fail = value;

  @override
  Future<void> setString(String key, String value) async {
    if (_switch.fail) throw StateError('preferences unwritable');
    await super.setString(key, value);
  }
}

class _WriteGate {
  final entered = Completer<void>();
  final gate = Completer<void>();
  var inFlight = 0;
  var maxInFlight = 0;
  var calls = 0;
}

/// Holds the first write until [gate] completes and counts writes that are
/// open at once, so a test can tell a serialized chain from racing writes.
class _GatedWritePrefs extends SharedPreferencesAsync {
  final state = _WriteGate();

  Completer<void> get entered => state.entered;
  Completer<void> get gate => state.gate;
  int get maxInFlight => state.maxInFlight;

  @override
  Future<void> setString(String key, String value) async {
    state.inFlight++;
    state.maxInFlight = math.max(state.maxInFlight, state.inFlight);
    try {
      state.calls++;
      if (state.calls == 1) {
        state.entered.complete();
        await state.gate.future;
      }
      await super.setString(key, value);
    } finally {
      state.inFlight--;
    }
  }
}

class _ReadGate {
  final entered = Completer<void>();
  final gate = Completer<void>();
  var calls = 0;
}

/// Holds the first read and returns the value it saw before the gate opened,
/// as an in-memory store does for a read issued before a write landed.
class _GatedReadPrefs extends SharedPreferencesAsync {
  final state = _ReadGate();

  Completer<void> get entered => state.entered;
  Completer<void> get gate => state.gate;

  @override
  Future<String?> getString(String key) async {
    final seen = await super.getString(key);
    state.calls++;
    if (state.calls == 1) {
      state.entered.complete();
      await state.gate.future;
    }
    return seen;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  PromptLibraryScope scope({
    String server = 'https://hermes.example',
    String account = 'alice',
  }) => PromptLibraryScope(serverKey: server, accountKey: account);

  PromptLibraryStore store({
    PromptLibraryScope? at,
    SharedPreferencesAsync? prefs,
    List<(String, Map<String, Object>)>? events,
  }) {
    final target = at ?? scope();
    if (events == null) {
      return PromptLibraryStore(scope: target, prefs: prefs);
    }
    return PromptLibraryStore(
      scope: target,
      prefs: prefs,
      events: (name, [attributes = const {}]) => events.add((name, attributes)),
    );
  }

  group('PromptLibraryStore', () {
    test('starts empty when nothing was saved', () async {
      final library = store();
      addTearDown(library.dispose);
      expect(library.loaded, isFalse);

      await library.load();

      expect(library.loaded, isTrue);
      expect(library.prompts, isEmpty);
      expect(
        await SharedPreferencesAsync().getString(library.storageKey),
        isNull,
      );
    });

    test('a save that lands during the first read survives it', () async {
      final prefs = _GatedReadPrefs();
      final library = store(prefs: prefs);
      addTearDown(library.dispose);

      final loading = library.load();
      await prefs.entered.future;
      expect(
        await library.create(title: 'Made now', body: 'Body'),
        PromptSaveResult.saved,
      );
      prefs.gate.complete();
      await loading;

      expect(library.loaded, isTrue);
      expect(library.prompts.map((p) => p.title), ['Made now']);
    });

    test('round-trips a save into a fresh store', () async {
      final first = store();
      addTearDown(first.dispose);
      await withClock(Clock.fixed(DateTime.utc(2026, 11, 3, 9, 30)), () async {
        await first.load();
        expect(
          await first.create(title: '  Review  ', body: '  Check the diff  '),
          PromptSaveResult.saved,
        );
      });
      expect(first.prompts.single.title, 'Review');
      expect(first.prompts.single.body, 'Check the diff');

      final second = store();
      addTearDown(second.dispose);
      await second.load();

      final prompt = second.prompts.single;
      expect(prompt.title, 'Review');
      expect(prompt.body, 'Check the diff');
      expect(prompt.createdAt, DateTime.utc(2026, 11, 3, 9, 30).toLocal());
      expect(prompt.updatedAt, prompt.createdAt);
    });

    test('an edit keeps the created time and moves the updated time', () async {
      final library = store();
      addTearDown(library.dispose);
      await library.load();
      await withClock(Clock.fixed(DateTime.utc(2026, 11, 3, 9)), () async {
        await library.create(title: 'Review', body: 'Check it');
      });
      final created = library.prompts.single.createdAt;

      await withClock(Clock.fixed(DateTime.utc(2026, 11, 4, 10)), () async {
        expect(
          await library.update(
            library.prompts.single.id,
            title: 'Review again',
            body: 'Check it twice',
          ),
          PromptSaveResult.saved,
        );
      });

      final edited = library.prompts.single;
      expect(edited.title, 'Review again');
      expect(edited.createdAt, created);
      expect(edited.updatedAt, DateTime.utc(2026, 11, 4, 10).toLocal());
    });

    test('lists newest-updated first', () async {
      final library = store();
      addTearDown(library.dispose);
      await library.load();
      await withClock(Clock.fixed(DateTime.utc(2026, 11, 1)), () async {
        await library.create(title: 'Older', body: 'a');
      });
      await withClock(Clock.fixed(DateTime.utc(2026, 11, 2)), () async {
        await library.create(title: 'Newer', body: 'b');
      });

      expect(library.prompts.map((p) => p.title), ['Newer', 'Older']);
    });

    test('refuses more than 200 prompts', () async {
      final library = store();
      addTearDown(library.dispose);
      await library.load();
      for (var i = 0; i < kMaxPrompts; i++) {
        expect(
          await library.create(title: 'Prompt $i', body: 'Body $i'),
          PromptSaveResult.saved,
        );
      }

      expect(
        await library.create(title: 'One more', body: 'Body'),
        PromptSaveResult.full,
      );
      expect(library.count, kMaxPrompts);
    });

    test('refuses an over-long title or body and changes nothing', () async {
      final library = store();
      addTearDown(library.dispose);
      await library.load();

      expect(
        await library.create(
          title: 't' * (kMaxPromptTitleLength + 1),
          body: 'Body',
        ),
        PromptSaveResult.titleTooLong,
      );
      expect(
        await library.create(
          title: 'Title',
          body: 'b' * (kMaxPromptBodyLength + 1),
        ),
        PromptSaveResult.bodyTooLong,
      );
      expect(
        await library.create(title: '  ', body: 'Body'),
        PromptSaveResult.titleEmpty,
      );
      expect(
        await library.create(title: 'Title', body: '  '),
        PromptSaveResult.bodyEmpty,
      );
      expect(library.prompts, isEmpty);
    });

    test(
      'counts a title and body in whole characters, not code units',
      () async {
        final library = store();
        addTearDown(library.dispose);
        await library.load();

        // 120 emoji are 240 UTF-16 units but 120 characters.
        expect(
          await library.create(title: '👍' * kMaxPromptTitleLength, body: 'b'),
          PromptSaveResult.saved,
        );
        expect(
          await library.create(
            title: '👍' * (kMaxPromptTitleLength + 1),
            body: 'b',
          ),
          PromptSaveResult.titleTooLong,
        );
        expect(
          await library.create(
            title: 'Title',
            body: '👍' * kMaxPromptBodyLength,
          ),
          PromptSaveResult.saved,
        );
        expect(
          await library.create(
            title: 'Title',
            body: '👍' * (kMaxPromptBodyLength + 1),
          ),
          PromptSaveResult.bodyTooLong,
        );
      },
    );

    test('accepts the limits themselves', () async {
      final library = store();
      addTearDown(library.dispose);
      await library.load();

      expect(
        await library.create(
          title: 't' * kMaxPromptTitleLength,
          body: 'b' * kMaxPromptBodyLength,
        ),
        PromptSaveResult.saved,
      );
    });

    test('skips corrupt rows instead of failing', () async {
      final stored = jsonEncode([
        {
          'id': 'good',
          'title': 'Readable',
          'body': 'Body',
          'createdAt': '2026-11-03T09:00:00.000Z',
          'updatedAt': '2026-11-03T09:00:00.000Z',
        },
        {'id': 'no-body', 'title': 'Missing body'},
        'not a row',
        {
          'id': 'bad-time',
          'title': 'Bad time',
          'body': 'Body',
          'createdAt': 'yesterday',
          'updatedAt': '2026-11-03T09:00:00.000Z',
        },
        42,
      ]);
      await SharedPreferencesAsync().setString(scope().storageKey, stored);

      final library = store();
      addTearDown(library.dispose);
      await library.load();

      expect(library.prompts.map((p) => p.title), ['Readable']);
    });

    test('reads a value that is not a list as empty', () async {
      final prefs = SharedPreferencesAsync();
      await prefs.setString(scope().storageKey, '{"nope": true}');
      final object = store();
      addTearDown(object.dispose);
      await object.load();
      expect(object.prompts, isEmpty);

      await prefs.setString(scope().storageKey, 'not json at all');
      final broken = store();
      addTearDown(broken.dispose);
      await broken.load();
      expect(broken.prompts, isEmpty);
    });

    test('delete removes one prompt', () async {
      final library = store();
      addTearDown(library.dispose);
      await library.load();
      await library.create(title: 'Keep', body: 'a');
      await library.create(title: 'Remove', body: 'b');
      final id = library.prompts.first.id;

      expect(await library.delete(id), isTrue);

      expect(library.prompts.map((p) => p.title), ['Keep']);
      final reloaded = store();
      addTearDown(reloaded.dispose);
      await reloaded.load();
      expect(reloaded.prompts.map((p) => p.title), ['Keep']);
    });

    test('logs outcomes and never the prompt text', () async {
      final events = <(String, Map<String, Object>)>[];
      final library = store(events: events);
      addTearDown(library.dispose);
      await library.load();

      await library.create(title: 'Secret title', body: 'Secret body');
      await library.create(title: 't' * (kMaxPromptTitleLength + 1), body: 'x');
      await library.delete(library.prompts.single.id);

      expect(events.map((e) => e.$1), [
        'chat.prompt_library.saved',
        'chat.prompt_library.saved',
        'chat.prompt_library.deleted',
      ]);
      final flat = events.map((e) => '${e.$1} ${e.$2}').join('\n');
      expect(flat, isNot(contains('Secret')));
    });
  });

  group('scoping', () {
    test('another account on the same server sees an empty library', () async {
      final alice = store();
      addTearDown(alice.dispose);
      await alice.load();
      await alice.create(title: 'Alice private', body: 'Alice body');

      final bob = store(at: scope(account: 'bob'));
      addTearDown(bob.dispose);
      await bob.load();

      expect(bob.prompts, isEmpty);
    });

    test('the same account on another server sees an empty library', () async {
      final first = store();
      addTearDown(first.dispose);
      await first.load();
      await first.create(title: 'First server', body: 'Body');

      final second = store(at: scope(server: 'https://other.example'));
      addTearDown(second.dispose);
      await second.load();

      expect(second.prompts, isEmpty);
    });

    test('the same account and server reads its own prompts again', () async {
      final first = store();
      addTearDown(first.dispose);
      await first.load();
      await first.create(title: 'Mine', body: 'Body');

      final again = store();
      addTearDown(again.dispose);
      await again.load();

      expect(again.prompts.single.title, 'Mine');
    });

    test(
      'deleteStored removes only that scope, and keeps no text in the key',
      () async {
        final alice = store();
        addTearDown(alice.dispose);
        await alice.load();
        await alice.create(title: 'Alice private', body: 'Alice body');
        final bob = store(at: scope(account: 'bob'));
        addTearDown(bob.dispose);
        await bob.load();
        await bob.create(title: 'Bob private', body: 'Bob body');

        await PromptLibraryStore.deleteStored(scope());

        final aliceAgain = store();
        addTearDown(aliceAgain.dispose);
        await aliceAgain.load();
        expect(aliceAgain.prompts, isEmpty);

        final bobAgain = store(at: scope(account: 'bob'));
        addTearDown(bobAgain.dispose);
        await bobAgain.load();
        expect(bobAgain.prompts.single.title, 'Bob private');

        final key = aliceAgain.storageKey;
        expect(key, startsWith(kPromptLibraryKeyPrefix));
        expect(key, isNot(contains('alice')));
        expect(key, isNot(contains('hermes.example')));
      },
    );

    test('scopeFor is null until both server and account are known', () {
      expect(promptLibraryScopeFor(serverUrl: null, accountKey: 'a'), isNull);
      expect(promptLibraryScopeFor(serverUrl: '', accountKey: 'a'), isNull);
      expect(
        promptLibraryScopeFor(serverUrl: 'https://s', accountKey: null),
        isNull,
      );
      expect(
        promptLibraryScopeFor(serverUrl: 'https://s', accountKey: 'a'),
        isNotNull,
      );
    });
  });

  group('writes', () {
    test('a failed write rolls the save back and reports it', () async {
      final prefs = _FailingWritePrefs();
      final library = store(prefs: prefs);
      addTearDown(library.dispose);
      await library.load();

      expect(
        await library.create(title: 'Lost', body: 'Body'),
        PromptSaveResult.notStored,
      );
      expect(library.prompts, isEmpty);
      expect(
        await SharedPreferencesAsync().getString(library.storageKey),
        isNull,
      );
    });

    test('a failed edit keeps the old prompt', () async {
      final prefs = _FailingWritePrefs(fail: false);
      final library = store(prefs: prefs);
      addTearDown(library.dispose);
      await library.load();
      await library.create(title: 'Kept', body: 'Old body');
      prefs.fail = true;

      expect(
        await library.update(
          library.prompts.single.id,
          title: 'Changed',
          body: 'New body',
        ),
        PromptSaveResult.notStored,
      );

      expect(library.prompts.single.title, 'Kept');
      expect(library.prompts.single.body, 'Old body');
    });

    test('a failed delete keeps the prompt', () async {
      final prefs = _FailingWritePrefs(fail: false);
      final library = store(prefs: prefs);
      addTearDown(library.dispose);
      await library.load();
      await library.create(title: 'Kept', body: 'Body');
      prefs.fail = true;

      expect(await library.delete(library.prompts.single.id), isFalse);
      expect(library.prompts.single.title, 'Kept');
    });

    test('clearing during a save leaves nothing stored', () async {
      final prefs = _GatedWritePrefs();
      final library = store(prefs: prefs);
      addTearDown(library.dispose);
      await library.load();

      final save = library.create(title: 'Late', body: 'Body');
      await prefs.entered.future;
      final clear = library.clearStored();
      prefs.gate.complete();

      expect(await save, PromptSaveResult.notStored);
      await clear;
      expect(
        await SharedPreferencesAsync().getString(library.storageKey),
        isNull,
      );
    });

    test('a save after a clear stores nothing', () async {
      final library = store();
      addTearDown(library.dispose);
      await library.load();
      await library.create(title: 'One', body: 'a');
      await library.clearStored();

      expect(
        await library.create(title: 'Two', body: 'b'),
        PromptSaveResult.notStored,
      );
      expect(
        await SharedPreferencesAsync().getString(library.storageKey),
        isNull,
      );
    });

    test('two quick saves are written one after the other', () async {
      final prefs = _GatedWritePrefs();
      final library = store(prefs: prefs);
      addTearDown(library.dispose);
      await library.load();

      final first = library.create(title: 'One', body: 'a');
      final second = library.create(title: 'Two', body: 'b');
      await prefs.entered.future;
      prefs.gate.complete();
      await Future.wait([first, second]);

      expect(prefs.maxInFlight, 1);
      final stored = jsonDecode(
        (await SharedPreferencesAsync().getString(library.storageKey))!,
      );
      expect(stored, hasLength(2));
    });
  });

  group('SavedPrompt auto title', () {
    test('takes the first line with its whitespace collapsed', () {
      expect(
        SavedPrompt.autoTitle('Sort these imports\nand group them'),
        'Sort these imports',
      );
      expect(SavedPrompt.autoTitle('   First   line  \nsecond'), 'First line');
    });

    test('cuts a long first line to the title limit without splitting a '
        'character', () {
      final title = SavedPrompt.autoTitle('${'a' * 119}👍👍\nbody');

      expect(title, '${'a' * 119}👍');
      expect(title.characters.length, 120);
      expect(title.length, 121);
      expect(title.runes.contains(0xFFFD), isFalse);
      expect(SavedPrompt.autoTitle('${'a' * 200}\nbody').length, 120);
    });
  });
}
