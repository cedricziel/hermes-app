import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';
import '../widgets/grouped_dialog.dart';
import '../widgets/grouped_form.dart';
import '../widgets/route_dismissal.dart';
import 'kanban_errors.dart';
import 'kanban_models.dart';
import 'kanban_repository.dart';
import 'widgets/kanban_board_settings_fields.dart';

/// Opens the dialog that edits a board's name, description, folder and
/// project, [onSaved] after the plugin accepted the change.
Future<void> showKanbanBoardSettingsDialog(
  BuildContext context, {
  required KanbanRepository repository,
  required KanbanBoardInfo board,
  VoidCallback? onSaved,
}) => showKanbanDialog<void>(
  context,
  textEntry: true,
  builder: (_) => KanbanBoardSettingsDialog(
    repository: repository,
    board: board,
    onSaved: onSaved,
  ),
);

class KanbanBoardSettingsDialog extends StatefulWidget {
  const KanbanBoardSettingsDialog({
    super.key,
    required this.repository,
    required this.board,
    this.onSaved,
  });

  final KanbanRepository repository;
  final KanbanBoardInfo board;
  final VoidCallback? onSaved;

  @override
  State<KanbanBoardSettingsDialog> createState() =>
      _KanbanBoardSettingsDialogState();
}

class _KanbanBoardSettingsDialogState extends State<KanbanBoardSettingsDialog> {
  late final _name = TextEditingController(text: widget.board.name);
  late final _description = TextEditingController(
    text: widget.board.description,
  );
  late final _folder = TextEditingController(
    text: widget.board.defaultWorkdir ?? '',
  );
  late String _projectId = widget.board.projectId;
  List<KanbanProject> _projects = const [];
  bool _projectsFailed = false;

  @override
  void initState() {
    super.initState();
    _loadProjects();
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _folder.dispose();
    super.dispose();
  }

  Future<void> _loadProjects() async {
    try {
      final projects = await widget.repository.loadProjects();
      if (mounted) setState(() => _projects = projects);
    } on Object {
      if (mounted) setState(() => _projectsFailed = true);
    }
  }

  Future<void> _save() async {
    final l10n = context.l10n;
    final board = widget.board;
    final name = _name.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.kanbanBoardsNameInvalid)));
      return;
    }
    final description = _description.text.trim();
    final folder = _folder.text.trim();
    final ok = await runKanbanAction(
      context,
      // Only what changed, so an unrelated save cannot clear a field the
      // plugin filled in from a project.
      () => widget.repository.renameBoard(
        board.slug,
        name: name == board.name ? null : name,
        description: description == board.description ? null : description,
        defaultWorkdir: folder == (board.defaultWorkdir ?? '') ? null : folder,
        projectId: _projectId == board.projectId ? null : _projectId,
      ),
    );
    if (!ok || !mounted) return;
    widget.onSaved?.call();
    dismissRoute(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return GroupedDialog(
      title: l10n.kanbanBoardSettingsTitle,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.widgetsCancel),
        ),
        FilledButton(onPressed: _save, child: Text(l10n.kanbanSaveAction)),
      ],
      children: [
        KanbanBoardSettingsFields(
          name: _name,
          description: _description,
          folder: _folder,
          folderHint:
              widget.board.defaultWorkdir ?? l10n.kanbanBoardSettingsFolderHint,
          projectId: _projectId,
          projects: _projects,
          onProjectChanged: (id) => setState(() => _projectId = id),
        ),
        if (_projectsFailed)
          GroupedFooter(l10n.kanbanBoardSettingsProjectsFailed, error: true),
      ],
    );
  }
}
