import 'package:flutter/foundation.dart';

import '../command_palette/content_palette_source.dart';
import '../command_palette/palette_models.dart';
import 'kanban_models.dart';

/// The board's tasks as palette rows, each naming its column.
List<PaletteResult> kanbanPaletteRows(
  KanbanBoard board,
  void Function(KanbanTask task) open,
) => [
  for (final column in board.columns)
    for (final task in column.tasks)
      PaletteResult(
        kind: PaletteKind.boardCard,
        label: task.title,
        detail: column.name,
        onRun: () => open(task),
      ),
];

/// The open board's tasks, while the board is on screen.
ContentPaletteSource kanbanPaletteSource({
  required KanbanBoard? Function() board,
  required bool Function() loaded,
  required void Function(KanbanTask task) open,
  required String Function() loadingHint,
  Listenable? changes,
}) => ContentPaletteSource(
  id: 'kanban',
  changes: changes,
  loadingHint: loadingHint,
  loadedRows: () {
    final value = board();
    if (value == null) {
      return (loaded: loaded(), rows: const <PaletteResult>[]);
    }
    return (loaded: true, rows: kanbanPaletteRows(value, open));
  },
);
