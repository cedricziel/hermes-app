import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../../theme/app_icons.dart';
import '../../../widgets/app_banner.dart';
import '../../../widgets/grouped_form.dart';
import '../../../widgets/grouped_list.dart';
import '../../../widgets/settings_scaffold.dart';
import '../../widgets/relative_time.dart';

/// The prompt editor: a title, the prompt's text, when it was added and last
/// changed, and a Delete row below them.
///
/// It owns its fields and takes plain values and callbacks; the caller saves
/// and deletes. [titleError] and [bodyError] sit under their fields, and
/// [banner] above the fields for an outcome that is not about one field.
class PromptLibraryEditor extends StatefulWidget {
  const PromptLibraryEditor({
    super.key,
    this.initialTitle = '',
    this.initialBody = '',
    this.createdAt,
    this.updatedAt,
    this.titleError,
    this.bodyError,
    this.banner,
    this.busy = false,
    required this.onSave,
    this.onDelete,
    this.onCancel,
  });

  final String initialTitle;
  final String initialBody;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? titleError;
  final String? bodyError;
  final String? banner;

  /// Disables Save while a save is out.
  final bool busy;

  final void Function(String title, String body) onSave;

  /// Null hides the Delete row (a prompt that is not saved yet).
  final VoidCallback? onDelete;

  /// Closes the editor without saving; the Mac dialog has no bar Cancel, so
  /// it draws one at the foot.
  final VoidCallback? onCancel;

  @override
  State<PromptLibraryEditor> createState() => _PromptLibraryEditorState();
}

class _PromptLibraryEditorState extends State<PromptLibraryEditor> {
  late final _title = TextEditingController(text: widget.initialTitle);
  late final _body = TextEditingController(text: widget.initialBody);

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final editing = widget.createdAt != null;
    final createdAt = widget.createdAt;
    final updatedAt = widget.updatedAt;
    return SettingsScaffold(
      title: editing
          ? l10n.chatPromptLibraryEditorEdit
          : l10n.chatPromptLibraryEditorNew,
      previousTitle: l10n.chatPromptLibraryTitle,
      cancel: true,
      formAction: SettingsFormAction(
        key: const Key('prompt-library-save'),
        label: l10n.chatPromptLibraryEditorSave,
        busy: widget.busy,
        onPressed: () => widget.onSave(_title.text, _body.text),
      ),
      body: GroupedListView(
        children: [
          if (widget.banner case final banner?)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
              child: AppBanner(tone: AppBannerTone.error, title: banner),
            ),
          GroupedSection(
            children: [
              GroupedTextFieldRow(
                key: const Key('prompt-library-title-field'),
                label: l10n.chatPromptLibraryEditorTitleLabel,
                hint: l10n.chatPromptLibraryEditorTitleHint,
                controller: _title,
                maxLines: 2,
                textCapitalization: TextCapitalization.sentences,
                errorText: widget.titleError,
              ),
              GroupedTextFieldRow(
                key: const Key('prompt-library-body-field'),
                label: l10n.chatPromptLibraryEditorBodyLabel,
                hint: l10n.chatPromptLibraryEditorBodyHint,
                controller: _body,
                minLines: 6,
                maxLines: null,
                textCapitalization: TextCapitalization.sentences,
                errorText: widget.bodyError,
              ),
            ],
          ),
          if (createdAt != null || updatedAt != null)
            GroupedSection(
              children: [
                if (createdAt != null)
                  GroupedRow(
                    title: l10n.chatPromptLibraryEditorAdded(
                      relativeTimeLabel(l10n, createdAt),
                    ),
                  ),
                if (updatedAt != null)
                  GroupedRow(
                    title: l10n.chatPromptLibraryEditorUpdated(
                      relativeTimeLabel(l10n, updatedAt),
                    ),
                  ),
              ],
            ),
          if (widget.onDelete case final onDelete?)
            GroupedSection(
              children: [
                GroupedRow(
                  key: const Key('prompt-library-delete'),
                  title: l10n.chatPromptLibraryEditorDelete,
                  leading: const AppIcon(AppIcons.delete),
                  destructive: true,
                  onTap: onDelete,
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Draws the Mac dialog's Cancel under the editor, since the Mac bar has no
/// Cancel of its own for a pushed page.
class PromptLibraryMacCancel extends StatelessWidget {
  const PromptLibraryMacCancel({super.key, required this.onCancel});

  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton(
        onPressed: onCancel,
        child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
      ),
    ),
  );
}
