import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/src/chat/prompt_library/prompt_library_store.dart';
import 'package:hermes_app/src/chat/prompt_library/saved_prompt.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  PromptLibraryStore store({List<(String, Map<String, Object>)>? events}) =>
      events == null
      ? PromptLibraryStore()
      : PromptLibraryStore(
          events: (name, [attributes = const {}]) =>
              events.add((name, attributes)),
        );

  group('PromptLibraryStore', () {
    test('starts empty when nothing was saved', () async {
      final library = store();
      addTearDown(library.dispose);
      expect(library.loaded, isFalse);

      await library.load();

      expect(library.loaded, isTrue);
      expect(library.prompts, isEmpty);
      expect(
        await SharedPreferencesAsync().getString(PromptLibraryStore.storageKey),
        isNull,
      );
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
      await SharedPreferencesAsync().setString(
        PromptLibraryStore.storageKey,
        stored,
      );

      final library = store();
      addTearDown(library.dispose);
      await library.load();

      expect(library.prompts.map((p) => p.title), ['Readable']);
    });

    test('reads a value that is not a list as empty', () async {
      final prefs = SharedPreferencesAsync();
      await prefs.setString(PromptLibraryStore.storageKey, '{"nope": true}');
      final object = store();
      addTearDown(object.dispose);
      await object.load();
      expect(object.prompts, isEmpty);

      await prefs.setString(PromptLibraryStore.storageKey, 'not json at all');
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

      await library.delete(id);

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

  group('SavedPrompt auto title', () {
    test('takes the first line with its whitespace collapsed', () {
      expect(
        SavedPrompt.autoTitle('Sort these imports\nand group them'),
        'Sort these imports',
      );
      expect(SavedPrompt.autoTitle('   First   line  \nsecond'), 'First line');
    });

    test('cuts a long first line to the title limit', () {
      final title = SavedPrompt.autoTitle('${'a' * 200}\nbody');
      expect(title.length, kMaxPromptTitleLength);
    });

    test('has a preview from the first non-blank line', () {
      final prompt = SavedPrompt(
        id: 'i',
        title: 'T',
        body: '\n\n  Check   the\ndiff',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );
      expect(prompt.preview, 'Check the');
    });
  });
}
