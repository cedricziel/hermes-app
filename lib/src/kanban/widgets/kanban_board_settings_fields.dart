import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../widgets/grouped_form.dart';
import '../../widgets/grouped_list.dart';
import '../kanban_models.dart';

/// The board settings dialog's rows, with no controller or request of their
/// own.
class KanbanBoardSettingsFields extends StatelessWidget {
  const KanbanBoardSettingsFields({
    super.key,
    required this.name,
    required this.description,
    required this.folder,
    required this.projectId,
    required this.projects,
    required this.onProjectChanged,
    this.folderHint,
  });

  final TextEditingController name, description, folder;
  final String projectId;
  final String? folderHint;
  final List<KanbanProject> projects;
  final ValueChanged<String> onProjectChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GroupedSection(
          children: [
            GroupedTextFieldRow(
              label: l10n.kanbanBoardSettingsName,
              controller: name,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
            ),
            GroupedTextFieldRow(
              label: l10n.kanbanBoardSettingsDescription,
              hint: l10n.kanbanBoardSettingsDescriptionHint,
              controller: description,
              textInputAction: TextInputAction.next,
            ),
            GroupedTextFieldRow(
              label: l10n.kanbanBoardSettingsFolder,
              hint: folderHint ?? l10n.kanbanBoardSettingsFolderHint,
              controller: folder,
              autocorrect: false,
              enableSuggestions: false,
              monospace: true,
              textInputAction: TextInputAction.done,
            ),
          ],
        ),
        GroupedSection(
          footer: l10n.kanbanBoardSettingsProjectFooter,
          children: [
            GroupedMenuRow<String>(
              title: l10n.kanbanBoardSettingsProject,
              selected: projectId,
              options: ['', ...projects.map((p) => p.id)],
              labelOf: (id) => id.isEmpty
                  ? l10n.kanbanBoardSettingsNoProject
                  : projects
                        .firstWhere(
                          (p) => p.id == id,
                          orElse: () => KanbanProject(id: id, name: id),
                        )
                        .name,
              onSelected: onProjectChanged,
            ),
          ],
        ),
      ],
    );
  }
}
