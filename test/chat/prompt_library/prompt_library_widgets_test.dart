import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/chat/prompt_library/prompt_library_models.dart';
import 'package:hermes_app/src/chat/prompt_library/widgets/prompt_library_editor.dart';
import 'package:hermes_app/src/chat/prompt_library/widgets/prompt_library_view.dart';
import 'package:hermes_app/src/theme/hermes_theme.dart';
import 'package:hermes_app/src/theme/material_ui_bridge.dart';

import '../../support/test_localizations.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 393,
  double height = 760,
  double scale = 1,
  Locale locale = const Locale('en'),
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: kTestLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildHermesLightTheme(platform: TargetPlatform.android),
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: AppThemeScopes(child: app!),
      ),
      home: Scaffold(body: child),
    ),
  );
  await tester.pump();
}

List<PromptRowModel> _rows(int count) => [
  for (var i = 0; i < count; i++)
    PromptRowModel(
      id: 'p$i',
      title: i.isEven ? 'Review prompt $i' : 'Explain error $i',
      body: 'Body line one for $i\nBody line two',
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime.utc(2026, 11, 3).subtract(Duration(hours: i)),
    ),
];

void main() {
  testWidgets('an empty library offers one way to add a prompt', (
    tester,
  ) async {
    var added = 0;
    await _pump(
      tester,
      PromptLibraryView(
        rows: const [],
        query: '',
        onQueryChanged: (_) {},
        onInsert: (_) {},
        onRowAction: (_, _) {},
        onAdd: () => added++,
      ),
    );

    expect(find.text('No saved prompts'), findsOneWidget);
    expect(
      find.text('Save a prompt from the composer, or add one here.'),
      findsOneWidget,
    );
    expect(find.text('Search prompts'), findsNothing);

    await tester.tap(find.byKey(const Key('prompt-library-empty-add')));
    expect(added, 1);
  });

  testWidgets('search appears above eight rows and only there', (tester) async {
    await _pump(
      tester,
      PromptLibraryView(
        rows: _rows(8),
        query: '',
        onQueryChanged: (_) {},
        onInsert: (_) {},
        onRowAction: (_, _) {},
      ),
    );
    expect(find.text('Search prompts'), findsNothing);

    await _pump(
      tester,
      PromptLibraryView(
        rows: _rows(9),
        query: '',
        onQueryChanged: (_) {},
        onInsert: (_) {},
        onRowAction: (_, _) {},
      ),
    );
    expect(find.text('Search prompts'), findsOneWidget);
  });

  testWidgets('a query filters by title and body', (tester) async {
    final rows = _rows(10);
    var query = '';
    await _pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => PromptLibraryView(
          rows: rows,
          query: query,
          onQueryChanged: (value) => setState(() => query = value),
          onInsert: (_) {},
          onRowAction: (_, _) {},
          onClearSearch: () => setState(() => query = ''),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'review');
    await tester.pumpAndSettle();

    expect(find.text('Review prompt 0'), findsOneWidget);
    expect(find.text('Explain error 1'), findsNothing);

    await tester.enterText(find.byType(TextField), 'nothing matches');
    await tester.pumpAndSettle();
    expect(find.text('No prompts match'), findsOneWidget);

    await tester.tap(find.byKey(const Key('prompt-library-clear-search')));
    await tester.pumpAndSettle();
    expect(find.text('Review prompt 0'), findsOneWidget);
  });

  testWidgets('a row is a named button that inserts, its menu is separate', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();

    PromptRowModel? inserted;
    await _pump(
      tester,
      PromptLibraryView(
        rows: _rows(3),
        query: '',
        onQueryChanged: (_) {},
        onInsert: (row) => inserted = row,
        onRowAction: (_, _) {},
      ),
    );

    final row = tester.getSemantics(find.text('Review prompt 0'));
    expect(row.label, contains('Review prompt 0'));
    expect(row.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

    await tester.tap(find.text('Review prompt 0'));
    expect(inserted?.id, 'p0');

    final menu = find.bySemanticsLabel('Actions for Review prompt 0');
    expect(menu, findsOneWidget);
    expect(
      tester
          .getSemantics(menu)
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isTrue,
    );
    semantics.dispose();
  });

  testWidgets('rows fit 320 points at twice the text size', (tester) async {
    await _pump(
      tester,
      PromptLibraryView(
        rows: _rows(10),
        query: '',
        onQueryChanged: (_) {},
        onInsert: (_) {},
        onRowAction: (_, _) {},
        onAdd: () {},
        onSaveCurrent: () {},
      ),
      width: 320,
      scale: 2,
      locale: const Locale('de'),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Prompt-Bibliothek'), findsOneWidget);
  });

  testWidgets('the editor sends what was typed and shows its errors', (
    tester,
  ) async {
    String? savedTitle;
    String? savedBody;
    await _pump(
      tester,
      PromptLibraryEditor(
        initialTitle: 'Old title',
        initialBody: 'Old body',
        titleError: 'Give the prompt a title.',
        createdAt: DateTime(2026, 11, 1),
        updatedAt: DateTime(2026, 11, 2),
        onSave: (title, body) {
          savedTitle = title;
          savedBody = body;
        },
        onDelete: () {},
      ),
    );

    expect(find.text('Give the prompt a title.'), findsOneWidget);
    expect(find.text('Delete prompt'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('prompt-library-title-field')),
      'New title',
    );
    await tester.enterText(
      find.byKey(const Key('prompt-library-body-field')),
      'New body',
    );
    await tester.tap(find.byKey(const Key('prompt-library-save')));

    expect(savedTitle, 'New title');
    expect(savedBody, 'New body');
  });

  testWidgets('a new editor has no delete row and saves', (tester) async {
    var saves = 0;
    await _pump(
      tester,
      PromptLibraryEditor(
        initialTitle: 'Auto title',
        initialBody: 'The draft',
        onSave: (_, _) => saves++,
      ),
    );

    expect(find.text('New prompt'), findsOneWidget);
    expect(find.text('Delete prompt'), findsNothing);
    expect(find.text('Auto title'), findsOneWidget);
    expect(find.text('The draft'), findsOneWidget);

    await tester.tap(find.byKey(const Key('prompt-library-save')));
    expect(saves, 1);
  });

  testWidgets('the editor fits 320 points at twice the text size', (
    tester,
  ) async {
    await _pump(
      tester,
      PromptLibraryEditor(
        initialTitle: 'A long title that has to wrap somewhere',
        initialBody: 'A body\nwith several lines\nand more',
        createdAt: DateTime(2026, 11, 1),
        updatedAt: DateTime(2026, 11, 2),
        onSave: (_, _) {},
        onDelete: () {},
      ),
      width: 320,
      scale: 2,
      locale: const Locale('de'),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Prompt bearbeiten'), findsOneWidget);
  });
}
