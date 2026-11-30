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
/// [takenSlugs] is read at submit time, so a board that arrives while the form
/// is open (a board-list refresh, for example) still refuses its name instead
/// of letting the plugin's idempotent create rename that board. [slugsChanged]
/// rebuilds the form when that source changes, so Create turns disabled as
/// soon as it can.
Future<String?> showKanbanNewBoardDialog(
  BuildContext context, {
  Set<String> Function()? takenSlugs,
  Listenable? slugsChanged,
}) => showKanbanDialog<String>(
  context,
  textEntry: true,
  builder: (_) =>
      KanbanNewBoardDialog(takenSlugs: takenSlugs, slugsChanged: slugsChanged),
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
    this.takenSlugs,
    this.slugsChanged,
  });

  final String initialName;

  /// Slugs that already belong to a board, read when the form validates
  /// rather than when it opens; a name deriving one is refused.
  final Set<String> Function()? takenSlugs;

  /// Notifies when [takenSlugs] can have changed, so the open form validates
  /// again and Create does not stay enabled for a slug that was just taken.
  final Listenable? slugsChanged;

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

  Set<String> get _taken => widget.takenSlugs?.call() ?? const {};

  bool get _canCreate =>
      _slug.isNotEmpty &&
      _slug.length <= kKanbanBoardSlugMaxLength &&
      !_taken.contains(_slug);

  String? _error(AppLocalizations l10n) {
    if (_name.text.trim().isEmpty) return null;
    if (_slug.isEmpty) return l10n.kanbanBoardsNameInvalid;
    if (_slug.length > kKanbanBoardSlugMaxLength) {
      return l10n.kanbanBoardsNameTooLong;
    }
    if (_taken.contains(_slug)) return l10n.kanbanBoardsNameTaken;
    return null;
  }

  void _submit() {
    if (!_canCreate) {
      // The list can have changed since the last build; show why now.
      setState(() {});
      return;
    }
    Navigator.pop(context, _name.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final listenable = widget.slugsChanged;
    if (listenable == null) return _dialog(context);
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) => _dialog(context),
    );
  }

  Widget _dialog(BuildContext context) {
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
          footer: slug.isEmpty || _error(l10n) != null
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
              // The shared row leaves the cap to the theme, whose error line is
              // a single line; these messages are sentences, and the longest
              // needs a handful of lines even at 3x text.
              errorMaxLines: 20,
              errorText: _error(l10n),
            ),
          ],
        ),
      ],
    );
  }
}
