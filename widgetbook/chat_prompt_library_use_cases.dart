import 'package:hermes_app/l10n/l10n.dart';
import 'package:hermes_app/src/chat/prompt_library/prompt_library_models.dart';
import 'package:hermes_app/src/chat/prompt_library/widgets/prompt_library_editor.dart';
import 'package:hermes_app/src/chat/prompt_library/widgets/prompt_library_view.dart';
import 'package:hermes_app/src/widgets/adaptive_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgetbook/widgetbook.dart';

import 'frame.dart';
import 'host.dart';

final _rows = [
  PromptRowModel(
    id: 'p1',
    title: 'Review a diff',
    body: 'Look over the diff and list the bugs it could introduce.',
    createdAt: DateTime(2026, 10, 20),
    updatedAt: DateTime(2026, 11, 3, 9),
  ),
  PromptRowModel(
    id: 'p2',
    title: 'Explain an error',
    body: 'Explain this error in plain words and name the file to change.',
    createdAt: DateTime(2026, 10, 22),
    updatedAt: DateTime(2026, 11, 2, 18),
  ),
  PromptRowModel(
    id: 'p3',
    title: 'House style',
    body: 'Rewrite this text in our house style: short sentences, no filler.',
    createdAt: DateTime(2026, 10, 25),
    updatedAt: DateTime(2026, 11, 1, 12),
  ),
  PromptRowModel(
    id: 'p4',
    title: 'Release notes',
    body: 'Write release notes for this change.',
    createdAt: DateTime(2026, 10, 26),
    updatedAt: DateTime(2026, 10, 30, 8),
  ),
  PromptRowModel(
    id: 'p5',
    title: 'Test plan',
    body: 'List the tests this change needs, one line each.',
    createdAt: DateTime(2026, 10, 27),
    updatedAt: DateTime(2026, 10, 29, 16),
  ),
];

final _manyRows = [
  ..._rows,
  for (var i = 0; i < 5; i++)
    PromptRowModel(
      id: 'extra$i',
      title: 'Extra prompt $i',
      body: 'A tenth prompt that makes the search field appear.',
      createdAt: DateTime(2026, 10, 1),
      updatedAt: DateTime(2026, 10, 2).subtract(Duration(days: i)),
    ),
];

PromptLibraryView _view({
  List<PromptRowModel>? rows,
  String query = '',
  bool draft = false,
}) => PromptLibraryView(
  rows: rows ?? _rows,
  query: query,
  onQueryChanged: (_) {},
  onInsert: (_) {},
  onRowAction: (_, _) {},
  onAdd: () {},
  onSaveCurrent: draft ? () {} : null,
  onClearSearch: () {},
  onCancel: () {},
);

/// A use case at 320 logical pixels and twice the text size, which the
/// catalog's own viewports do not cover.
Widget _narrow(Widget child) => Builder(
  builder: (context) => MediaQuery(
    data: MediaQuery.of(context)
        .copyWith(textScaler: const TextScaler.linear(2)),
    child: SizedBox(width: 320, height: 700, child: child),
  ),
);

WidgetbookNode chatPromptLibraryNode() => WidgetbookFolder(
  name: 'Chat prompt library',
  children: [
    WidgetbookComponent(
      name: 'PromptLibraryView',
      useCases: [
        ...onEachPlatform('Empty', (_) => fill(_view(rows: const []))),
        ...onEachPlatform('Rows', (_) => fill(_view())),
        ...onEachPlatform(
          'Search results',
          (_) => fill(_view(rows: _manyRows, query: 'review')),
        ),
        ...onEachPlatform(
          'No match',
          (_) => fill(_view(rows: _manyRows, query: 'nothing here')),
        ),
        ...onEachPlatform(
          'With the draft action',
          (_) => fill(_view(draft: true)),
        ),
        ...onEachPlatform('320 points at 2x text', (_) => _narrow(_view())),
      ],
    ),
    WidgetbookComponent(
      name: 'PromptLibraryEditor',
      useCases: [
        ...onEachPlatform(
          'New',
          (_) => fill(const PromptLibraryEditor(onSave: _noopSave)),
        ),
        ...onEachPlatform(
          'Editing',
          (_) => fill(
            PromptLibraryEditor(
              initialTitle: 'Review a diff',
              initialBody:
                  'Look over the diff and list the bugs it could introduce.',
              createdAt: DateTime(2026, 10, 20),
              updatedAt: DateTime(2026, 11, 3),
              onSave: _noopSave,
              onDelete: _noop,
            ),
          ),
        ),
        ...onEachPlatform(
          'Errors',
          (_) => fill(
            PromptLibraryEditor(
              initialTitle: 'Review a diff',
              initialBody: '',
              titleError: 'The title can be at most 120 characters.',
              bodyError: 'The prompt is empty.',
              onSave: _noopSave,
              onDelete: _noop,
            ),
          ),
        ),
        ...onEachPlatform(
          '320 points at 2x text',
          (_) => _narrow(
            PromptLibraryEditor(
              initialTitle: 'A long title that has to wrap somewhere',
              initialBody: 'A body\nwith several lines\nand more',
              createdAt: DateTime(2026, 10, 20),
              updatedAt: DateTime(2026, 11, 3),
              onSave: _noopSave,
              onDelete: _noop,
            ),
          ),
        ),
      ],
    ),
    WidgetbookComponent(
      name: 'Delete confirmation',
      useCases: onEachPlatform(
        'Open',
        (_) => openOnShow(
          (context) => showDestructiveConfirm(
            context,
            title: context.l10n.chatPromptLibraryDeleteTitle,
            message: context.l10n.chatPromptLibraryDeleteMessage(
              'Review a diff',
            ),
            confirmLabel: context.l10n.chatPromptLibraryDeleteConfirm,
            cancelLabel: MaterialLocalizations.of(context).cancelButtonLabel,
          ),
        ),
      ),
    ),
  ],
);

void _noop() {}

void _noopSave(String title, String body) {}
