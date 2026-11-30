import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/platform_chrome.dart';
import '../../../widgets/adaptive_popup_menu_button.dart';
import '../../../widgets/grouped_list.dart';
import '../../../widgets/named_popup_menu_button.dart';
import '../../../widgets/settings_scaffold.dart';
import '../../../widgets/settings_search_field.dart';
import '../../../widgets/state_message.dart';
import '../prompt_library_models.dart';
import '../../widgets/relative_time.dart';

/// What a row's menu offers.
enum PromptLibraryRowAction { edit, delete }

/// The prompt library's list: a bar with the add and save-current actions, a
/// search field once there are more than [kPromptLibrarySearchThreshold] rows
/// or a query is entered, the saved prompts, and the empty and no-match
/// states.
///
/// It takes plain rows and callbacks. The row's own tap inserts its prompt;
/// the menu beside it edits or deletes. On the Mac the dialog has no bar
/// Cancel, so [onCancel] draws one at the foot.
class PromptLibraryView extends StatelessWidget {
  const PromptLibraryView({
    super.key,
    required this.rows,
    required this.query,
    required this.onQueryChanged,
    required this.onInsert,
    required this.onRowAction,
    this.onAdd,
    this.onSaveCurrent,
    this.onClearSearch,
    this.onCancel,
  });

  final List<PromptRowModel> rows;
  final String query;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<PromptRowModel> onInsert;
  final void Function(PromptRowModel row, PromptLibraryRowAction action)
  onRowAction;
  final VoidCallback? onAdd;
  final VoidCallback? onSaveCurrent;
  final VoidCallback? onClearSearch;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final chrome = platformChromeOf(context);
    final mac = chrome == PlatformChrome.macos;
    final showSearch =
        rows.length > kPromptLibrarySearchThreshold || query.trim().isNotEmpty;
    final shown = filterPromptRows(rows, query);
    return SettingsScaffold(
      title: l10n.chatPromptLibraryTitle,
      subtitle: rows.isEmpty
          ? null
          : l10n.chatPromptLibrarySubtitle(rows.length),
      cancel: true,
      search: showSearch
          ? SettingsSearch(
              query: query,
              hint: l10n.chatPromptLibrarySearchHint,
              onChanged: onQueryChanged,
            )
          : null,
      actions: [
        if (onSaveCurrent != null)
          SettingsBarAction(
            key: const Key('prompt-library-save-current'),
            label: l10n.chatPromptLibrarySaveCurrent,
            icon: AppIcons.copyOutlined,
            onPressed: onSaveCurrent,
          ),
        if (onAdd != null)
          SettingsBarAction(
            key: const Key('prompt-library-add'),
            label: l10n.chatPromptLibraryAdd,
            icon: AppIcons.add,
            onPressed: onAdd,
          ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _body(context, shown)),
          if (mac)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: onCancel,
                  child: Text(
                    MaterialLocalizations.of(context).cancelButtonLabel,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, List<PromptRowModel> shown) {
    final l10n = context.l10n;
    if (rows.isEmpty) {
      return StateMessage(
        icon: AppIcons.memory,
        title: l10n.chatPromptLibraryEmptyTitle,
        detail: l10n.chatPromptLibraryEmptyDetail,
        action: onAdd == null
            ? null
            : OutlinedButton(
                key: const Key('prompt-library-empty-add'),
                onPressed: onAdd,
                child: Text(l10n.chatPromptLibraryEmptyAction),
              ),
      );
    }
    if (shown.isEmpty) {
      return StateMessage(
        icon: AppIcons.search,
        title: l10n.chatPromptLibraryNoMatchTitle,
        detail: l10n.chatPromptLibraryNoMatchDetail,
        action: onClearSearch == null
            ? null
            : OutlinedButton(
                key: const Key('prompt-library-clear-search'),
                onPressed: onClearSearch,
                child: Text(l10n.chatPromptLibraryClearSearch),
              ),
      );
    }
    return GroupedListView(
      children: [
        GroupedSection(
          footer: l10n.chatPromptLibraryFooter,
          children: [
            for (final row in shown)
              GroupedRow(
                key: ValueKey('prompt-library-row-${row.id}'),
                title: row.title,
                subtitle: _preview(row.body),
                value: relativeTimeLabel(l10n, row.updatedAt),
                separateTrailing: true,
                onTap: () => onInsert(row),
                trailing: NamedPopupMenuButton<PromptLibraryRowAction>(
                  key: ValueKey('prompt-library-row-menu-${row.id}'),
                  label: l10n.chatPromptLibraryRowActions(row.title),
                  icon: AppIcons.more,
                  itemBuilder: (context) => [
                    AdaptiveMenuItem(
                      value: PromptLibraryRowAction.edit,
                      child: Text(l10n.chatPromptLibraryEdit),
                    ),
                    AdaptiveMenuItem(
                      value: PromptLibraryRowAction.delete,
                      destructive: true,
                      child: Text(l10n.chatPromptLibraryDelete),
                    ),
                  ],
                  onSelected: (action) => onRowAction(row, action),
                ),
              ),
          ],
        ),
      ],
    );
  }

  /// The body's first non-blank line, its whitespace runs collapsed.
  static String _preview(String body) {
    for (final line in body.split('\n')) {
      final collapsed = line.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (collapsed.isNotEmpty) return collapsed;
    }
    return body.trim().replaceAll(RegExp(r'\s+'), ' ');
  }
}
