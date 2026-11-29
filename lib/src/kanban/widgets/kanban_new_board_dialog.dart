import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../widgets/grouped_dialog.dart';
import '../../widgets/grouped_form.dart';
import '../../widgets/grouped_list.dart';
import '../kanban_errors.dart';

/// The longest slug the plugin accepts (`^[a-z0-9][a-z0-9-_]{0,63}$`).
const kKanbanBoardSlugMaxLength = 64;

/// `Ops team!` becomes `ops-team`, the shape the plugin accepts for a slug.
String kanbanBoardSlugFor(String name) => name
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
    .replaceAll(RegExp(r'^-+|-+$'), '');

/// Asks for a new board's name; null when cancelled.
///
/// [takenSlugs] are the boards the app already knows, so a name that would
/// reuse one is refused before the plugin's idempotent create could rename
/// that board instead of making a new one.
Future<String?> showKanbanNewBoardDialog(
  BuildContext context, {
  Set<String> takenSlugs = const {},
}) => showKanbanDialog<String>(
  context,
  textEntry: true,
  builder: (_) => KanbanNewBoardDialog(takenSlugs: takenSlugs),
);

/// Names a new board: the name, and the slug the plugin derives from it. Pops
/// the typed name for Create and null for Cancel; the name always leaves a
/// slug the plugin accepts and that no known board uses.
///
/// [initialName] only seeds the field, so a catalog can show each state.
class KanbanNewBoardDialog extends StatefulWidget {
  const KanbanNewBoardDialog({
    super.key,
    this.initialName = '',
    this.takenSlugs = const {},
  });

  final String initialName;

  /// Slugs that already belong to a board; a name deriving one is refused.
  final Set<String> takenSlugs;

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

  bool get _canCreate =>
      _slug.isNotEmpty &&
      _slug.length <= kKanbanBoardSlugMaxLength &&
      !widget.takenSlugs.contains(_slug);

  String? _error(AppLocalizations l10n) {
    if (_name.text.trim().isEmpty) return null;
    if (_slug.isEmpty) return l10n.kanbanBoardsNameInvalid;
    if (_slug.length > kKanbanBoardSlugMaxLength) {
      return l10n.kanbanBoardsNameTooLong;
    }
    if (widget.takenSlugs.contains(_slug)) return l10n.kanbanBoardsNameTaken;
    return null;
  }

  void _submit() {
    if (!_canCreate) return;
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
          onPressed: _canCreate ? _submit : null,
          child: Text(l10n.kanbanBoardsCreate),
        ),
      ],
      children: [
        GroupedSection(
          // The slug is what the plugin, its CLI and other clients name the
          // board by, so it shows while the name is typed.
          footer: slug.isEmpty || !_canCreate
              ? null
              : l10n.kanbanBoardsSlug(slug),
          children: [
            GroupedTextFieldRow(
              label: l10n.kanbanBoardsNameHint,
              hint: l10n.kanbanBoardsNamePlaceholder,
              controller: _name,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
              errorMaxLines: 5,
              errorText: _error(l10n),
            ),
          ],
        ),
      ],
    );
  }
}
