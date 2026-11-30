import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/app_lock/app_lock_controller.dart';
import 'package:hermes_app/src/chat/prompt_library/prompt_insertion.dart';
import 'package:hermes_app/src/chat/prompt_library/prompt_library_sheet.dart';
import 'package:hermes_app/src/chat/prompt_library/prompt_library_store.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../../support/fake_device_authenticator.dart';
import '../../support/test_localizations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  Future<void> pumpHost(
    WidgetTester tester, {
    required PromptLibraryStore store,
    required TextEditingController composer,
    required List<String> inserted,
    AppLockController? lock,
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
    final store = PromptLibraryStore();
    addTearDown(store.dispose);
    await store.load();
    for (final title in titles) {
      await store.create(title: title, body: 'Check the diff for $title');
    }
    return store;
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
    final store = PromptLibraryStore();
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
}
