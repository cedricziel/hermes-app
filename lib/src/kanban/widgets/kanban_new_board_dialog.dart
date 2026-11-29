import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../widgets/grouped_dialog.dart';
import '../../widgets/grouped_form.dart';
import '../../widgets/grouped_list.dart';
import '../kanban_errors.dart';

/// Asks for a new board's name; null when cancelled.
Future<String?> showKanbanNewBoardDialog(BuildContext context) =>
    showKanbanDialog<String>(
      context,
      textEntry: true,
      builder: (_) => const KanbanNewBoardDialog(),
    );

/// `Ops team!` becomes `ops-team`, the shape the plugin accepts for a slug.
String kanbanBoardSlugFor(String name) => name
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
    .replaceAll(RegExp(r'^-+|-+$'), '');

/// Names a new board: the name, and the slug the plugin derives from it. Pops
/// the typed name for Create and null for Cancel; the name always leaves a
/// slug, so a caller never sends one the plugin would reject for its shape.
///
/// [initialName] only seeds the field, so a catalog can show each state.
class KanbanNewBoardDialog extends StatefulWidget {
  const KanbanNewBoardDialog({super.key, this.initialName = ''});

  final String initialName;

  @override
  State<KanbanNewBoardDialog> createState() => _KanbanNewBoardDialogState();
}

class _KanbanNewBoardDialogState extends State<KanbanNewBoardDialog> {
  late final _name = TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String get _slug => kanbanBoardSlugFor(_name.text);

  void _submit() {
    if (_slug.isEmpty) return;
    Navigator.pop(context, _name.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final slug = _slug;
    return GroupedDialog(
      title: l10n.kanbanBoardsNew,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.widgetsCancel),
        ),
        FilledButton(
          onPressed: slug.isEmpty ? null : _submit,
          child: Text(l10n.kanbanBoardsCreate),
        ),
      ],
      children: [
        GroupedSection(
          // The slug is what the plugin, its CLI and other clients name the
          // board by, so it shows while the name is typed.
          footer: slug.isEmpty ? null : l10n.kanbanBoardsSlug(slug),
          children: [
            GroupedTextFieldRow(
              label: l10n.kanbanBoardsNameHint,
              hint: l10n.kanbanBoardsNamePlaceholder,
              controller: _name,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
              errorText: _name.text.trim().isNotEmpty && slug.isEmpty
                  ? l10n.kanbanBoardsNameInvalid
                  : null,
            ),
          ],
        ),
      ],
    );
  }
}
