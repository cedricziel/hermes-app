import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/app_lock/app_lock_controller.dart';
import 'package:hermes_app/src/chat/prompt_library/prompt_insertion.dart';
import 'package:hermes_app/src/chat/prompt_library/prompt_library_scope.dart';
import 'package:hermes_app/src/chat/prompt_library/prompt_library_sheet.dart';
import 'package:hermes_app/src/chat/prompt_library/prompt_library_store.dart';
import 'package:hermes_app/src/chat/prompt_library/saved_prompt.dart';
import 'package:hermes_app/src/telemetry/breadcrumbs.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/fake_device_authenticator.dart';
import '../../support/recorded_breadcrumbs.dart';
import '../../support/test_localizations.dart';

class _WriteSwitch {
  _WriteSwitch(this.fail);

  bool fail;
}

/// A preferences store whose writes fail while [fail] is true, to prove the
/// editor keeps the text, a delete keeps the row, and the app says so.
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

PromptLibraryScope _scope() => const PromptLibraryScope(
  serverKey: 'https://hermes.example',
  accountKey: 'alice',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  PromptLibraryStore makeStore({SharedPreferencesAsync? prefs}) =>
      PromptLibraryStore(scope: _scope(), prefs: prefs);

  Future<void> pumpHost(
    WidgetTester tester, {
    required PromptLibraryStore store,
    required TextEditingController composer,
    required List<String> inserted,
    AppLockController? lock,
    Breadcrumbs breadcrumbs = Breadcrumbs.none,
  }) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: kTestLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildHermesLightTheme(platform: TargetPlatform.android),
        builder: (context, app) => AppThemeScopes(child: app!),
        home: Scaffold(
          body: Column(
            children: [
              TextField(controller: composer),
              TextButton(
                onPressed: () => showPromptLibrary(
                  tester.element(find.byType(Scaffold)),
                  store: store,
                  draft: composer.text,
                  lock: lock,
                  breadcrumbs: breadcrumbs,
                  onInsert: (body) {
                    inserted.add(body);
                    composer.value = insertPrompt(composer.value, body);
                  },
                ),
                child: const Text('Open library'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
  }

  Future<PromptLibraryStore> seeded(List<String> titles) async {
    final store = makeStore();
    addTearDown(store.dispose);
    await store.load();
    for (final title in titles) {
      await store.create(title: title, body: 'Check the diff for $title');
    }
    return store;
  }

  Future<void> openAddEditor(
    WidgetTester tester, {
    String? title,
    String? body,
  }) async {
    final emptyAdd = find.byKey(const Key('prompt-library-empty-add'));
    await tester.tap(
      emptyAdd.evaluate().isEmpty
          ? find.byKey(const Key('prompt-library-add'))
          : emptyAdd,
    );
    await tester.pumpAndSettle();
    if (title != null) {
      await tester.enterText(
        find.byKey(const Key('prompt-library-title-field')),
        title,
      );
    }
    if (body != null) {
      await tester.enterText(
        find.byKey(const Key('prompt-library-body-field')),
        body,
      );
    }
    await tester.tap(find.byKey(const Key('prompt-library-save')));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'a row inserts at the cursor, closes the sheet and sends nothing',
    (tester) async {
      final store = await seeded(['Review']);
      final composer = TextEditingController(text: 'First line');
      addTearDown(composer.dispose);
      final inserted = <String>[];
      await pumpHost(
        tester,
        store: store,
        composer: composer,
        inserted: inserted,
      );

      await tester.tap(find.text('Open library'));
      await tester.pumpAndSettle();
      expect(find.text('Prompt library'), findsOneWidget);

      await tester.tap(find.text('Review'));
      await tester.pumpAndSettle();

      expect(composer.text, 'First line\n\nCheck the diff for Review');
      expect(inserted, ['Check the diff for Review']);
      expect(find.text('Prompt library'), findsNothing);
    },
  );

  testWidgets('the current composer text is saved from the library', (
    tester,
  ) async {
    final store = makeStore();
    addTearDown(store.dispose);
    await store.load();
    final composer = TextEditingController(
      text: 'Sort these imports\nand group them',
    );
    addTearDown(composer.dispose);
    await pumpHost(tester, store: store, composer: composer, inserted: []);

    await tester.tap(find.text('Open library'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('prompt-library-save-current')));
    await tester.pumpAndSettle();

    final titleField = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('prompt-library-title-field')),
        matching: find.byType(TextField),
      ),
    );
    expect(titleField.controller?.text, 'Sort these imports');

    await tester.tap(find.byKey(const Key('prompt-library-save')));
    await tester.pumpAndSettle();

    expect(store.prompts.single.title, 'Sort these imports');
    expect(store.prompts.single.body, composer.text);
    expect(
      find.byKey(ValueKey('prompt-library-row-${store.prompts.single.id}')),
      findsOneWidget,
    );
    expect(composer.text, 'Sort these imports\nand group them');
  });

  testWidgets('edit renames a prompt', (tester) async {
    final store = await seeded(['Review']);
    final composer = TextEditingController();
    addTearDown(composer.dispose);
    await pumpHost(tester, store: store, composer: composer, inserted: []);

    await tester.tap(find.text('Open library'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(
        ValueKey('prompt-library-row-menu-${store.prompts.single.id}'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('prompt-library-title-field')),
      'Review renamed',
    );
    await tester.tap(find.byKey(const Key('prompt-library-save')));
    await tester.pumpAndSettle();

    expect(store.prompts.single.title, 'Review renamed');
    expect(find.text('Review renamed'), findsOneWidget);
  });

  testWidgets('delete asks first and a Cancel keeps the prompt', (
    tester,
  ) async {
    final store = await seeded(['Review']);
    final composer = TextEditingController();
    addTearDown(composer.dispose);
    await pumpHost(tester, store: store, composer: composer, inserted: []);
    final id = store.prompts.single.id;

    await tester.tap(find.text('Open library'));
    await tester.pumpAndSettle();

    Future<void> askDelete() async {
      await tester.tap(find.byKey(ValueKey('prompt-library-row-menu-$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
    }

    await askDelete();
    expect(find.text('Delete this prompt?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.count, 1);

    await askDelete();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(store.count, 0);
    expect(find.text('Review'), findsNothing);
    expect(find.text('No saved prompts'), findsOneWidget);
  });

  testWidgets('App Lock closes the library and its editor', (tester) async {
    final store = await seeded(['Secret prompt']);
    final composer = TextEditingController();
    addTearDown(composer.dispose);
    final lock = AppLockController(authenticator: FakeDeviceAuthenticator());
    addTearDown(lock.dispose);
    await lock.load();
    expect(await lock.setEnabled(true), isTrue);

    await pumpHost(
      tester,
      store: store,
      composer: composer,
      inserted: [],
      lock: lock,
    );

    await tester.tap(find.text('Open library'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(
        ValueKey('prompt-library-row-menu-${store.prompts.single.id}'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Edit prompt'), findsOneWidget);

    lock.didChangeAppLifecycleState(AppLifecycleState.inactive);
    await tester.pumpAndSettle();

    expect(find.text('Edit prompt'), findsNothing);
    expect(find.text('Prompt library'), findsNothing);
    expect(find.text('Secret prompt'), findsNothing);
  });

  group('the editor words every refusal', () {
    Future<void> pumpEmpty(WidgetTester tester) async {
      final store = makeStore();
      addTearDown(store.dispose);
      await store.load();
      final composer = TextEditingController();
      addTearDown(composer.dispose);
      await pumpHost(tester, store: store, composer: composer, inserted: []);
      await tester.tap(find.text('Open library'));
      await tester.pumpAndSettle();
    }

    testWidgets('an empty title', (tester) async {
      await pumpEmpty(tester);

      await openAddEditor(tester, body: 'A body');

      expect(find.text('Give the prompt a title.'), findsOneWidget);
      expect(find.text('New prompt'), findsOneWidget);
    });

    testWidgets('an empty body', (tester) async {
      await pumpEmpty(tester);

      await openAddEditor(tester, title: 'A title');

      expect(find.text('The prompt is empty.'), findsOneWidget);
    });

    testWidgets('an over-long title', (tester) async {
      await pumpEmpty(tester);

      await openAddEditor(
        tester,
        title: 't' * (kMaxPromptTitleLength + 1),
        body: 'A body',
      );

      expect(
        find.text(
          'The title can be at most $kMaxPromptTitleLength characters.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('an over-long body', (tester) async {
      await pumpEmpty(tester);

      await openAddEditor(
        tester,
        title: 'A title',
        body: 'b' * (kMaxPromptBodyLength + 1),
      );

      expect(
        find.text(
          'The prompt can be at most $kMaxPromptBodyLength characters.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a full library', (tester) async {
      final store = makeStore();
      addTearDown(store.dispose);
      await store.load();
      for (var i = 0; i < kMaxPrompts; i++) {
        await store.create(title: 'Prompt $i', body: 'Body $i');
      }
      final composer = TextEditingController();
      addTearDown(composer.dispose);
      await pumpHost(tester, store: store, composer: composer, inserted: []);
      await tester.tap(find.text('Open library'));
      await tester.pumpAndSettle();

      await openAddEditor(tester, title: 'One more', body: 'Body');

      expect(
        find.text('The library is full. Delete a prompt to add another.'),
        findsOneWidget,
      );
      expect(store.count, kMaxPrompts);
    });

    testWidgets('a prompt deleted while it is edited', (tester) async {
      final store = await seeded(['Review']);
      final composer = TextEditingController();
      addTearDown(composer.dispose);
      await pumpHost(tester, store: store, composer: composer, inserted: []);
      await tester.tap(find.text('Open library'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          ValueKey('prompt-library-row-menu-${store.prompts.single.id}'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();

      await store.delete(store.prompts.single.id);
      await tester.tap(find.byKey(const Key('prompt-library-save')));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'This prompt was deleted. Close the editor to see your library.',
        ),
        findsOneWidget,
      );
    });
  });

  testWidgets('a failed write keeps the editor open and says so', (
    tester,
  ) async {
    final store = makeStore(prefs: _FailingWritePrefs());
    addTearDown(store.dispose);
    await store.load();
    final composer = TextEditingController();
    addTearDown(composer.dispose);
    await pumpHost(tester, store: store, composer: composer, inserted: []);
    await tester.tap(find.text('Open library'));
    await tester.pumpAndSettle();

    await openAddEditor(tester, title: 'A title', body: 'A body');

    expect(find.text("Couldn't save this prompt."), findsOneWidget);
    expect(find.text('New prompt'), findsOneWidget);
    expect(store.prompts, isEmpty);
  });

  testWidgets('a failed delete keeps the row and says so', (tester) async {
    final prefs = _FailingWritePrefs(fail: false);
    final store = makeStore(prefs: prefs);
    addTearDown(store.dispose);
    await store.load();
    await store.create(title: 'Kept', body: 'Body');
    prefs.fail = true;
    final composer = TextEditingController();
    addTearDown(composer.dispose);
    await pumpHost(tester, store: store, composer: composer, inserted: []);
    await tester.tap(find.text('Open library'));
    await tester.pumpAndSettle();
    final id = store.prompts.single.id;

    await tester.tap(find.byKey(ValueKey('prompt-library-row-menu-$id')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text("Couldn't delete this prompt."), findsOneWidget);
    expect(find.text('Kept'), findsOneWidget);
    expect(store.count, 1);
  });

  testWidgets('a failed delete in the editor keeps it open', (tester) async {
    final prefs = _FailingWritePrefs(fail: false);
    final store = makeStore(prefs: prefs);
    addTearDown(store.dispose);
    await store.load();
    await store.create(title: 'Kept', body: 'Body');
    prefs.fail = true;
    final composer = TextEditingController();
    addTearDown(composer.dispose);
    await pumpHost(tester, store: store, composer: composer, inserted: []);
    await tester.tap(find.text('Open library'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(
        ValueKey('prompt-library-row-menu-${store.prompts.single.id}'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('prompt-library-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text("Couldn't delete this prompt."), findsOneWidget);
    expect(find.text('Edit prompt'), findsOneWidget);
    expect(store.count, 1);
  });

  testWidgets('opening the library records counts only', (tester) async {
    final recorded = RecordedBreadcrumbs();
    final store = await seeded(['Secret prompt']);
    final composer = TextEditingController();
    addTearDown(composer.dispose);
    await pumpHost(
      tester,
      store: store,
      composer: composer,
      inserted: [],
      breadcrumbs: recorded.breadcrumbs,
    );

    await tester.tap(find.text('Open library'));
    await tester.pumpAndSettle();

    expect(recorded.named('chat.prompt_library.opened'), [
      {'source': 'composer', 'count': '1-5'},
    ]);
    expect(recorded.text, isNot(contains('Secret')));
    expect(recorded.text, isNot(contains('Check the diff')));
  });
}
