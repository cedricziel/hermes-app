import '../command_palette/content_palette_source.dart';
import '../command_palette/palette_models.dart';
import 'kanban_board_controller.dart';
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
  required KanbanBoardController controller,
  required void Function(KanbanTask task) open,
  required String Function() loadingHint,
}) => ContentPaletteSource(
  id: 'kanban',
  changes: controller,
  loadingHint: loadingHint,
  loadedRows: () {
    final board = controller.board;
    if (board == null) {
      return (loaded: false, rows: const <PaletteResult>[]);
    }
    return (loaded: true, rows: kanbanPaletteRows(board, open));
  },
);
