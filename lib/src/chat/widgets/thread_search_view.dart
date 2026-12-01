import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../theme/app_icons.dart';
import '../../theme/hermes_theme.dart';
import '../../theme/platform_chrome.dart';
import '../../widgets/named_icon_button.dart';
import '../chat_models.dart';
import '../thread_search.dart';
import 'branch_glyph.dart';
import 'relative_time.dart';
import 'sidebar_row.dart';

/// The search field above the thread list. It shows [query] and reports each
/// edit; clearing it reports an empty query.
class ThreadSearchField extends StatefulWidget {
  const ThreadSearchField({
    super.key,
    required this.query,
    required this.onChanged,
    this.focusNode,
  });

  final String query;
  final ValueChanged<String> onChanged;

  /// Lets a caller put the cursor in the field, as Find does on an iPad.
  final FocusNode? focusNode;

  @override
  State<ThreadSearchField> createState() => _ThreadSearchFieldState();
}

class _ThreadSearchFieldState extends State<ThreadSearchField> {
  late final _text = TextEditingController(text: widget.query);

  @override
  void didUpdateWidget(ThreadSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != _text.text) _text.text = widget.query;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final subtle = context.hermesColors.subtleText;
    return TextField(
      key: const Key('thread-search-field'),
      controller: _text,
      focusNode: widget.focusNode,
      onChanged: widget.onChanged,
      textInputAction: TextInputAction.search,
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        isDense: true,
        hintText: context.l10n.chatWidgetsSearchHint,
        prefixIcon: AppIcon(AppIcons.search, size: 18, color: subtle),
        prefixIconConstraints: const BoxConstraints(minWidth: 36),
        suffixIcon: widget.query.isEmpty
            ? null
            : NamedIconButton(
                label: context.l10n.chatWidgetsSearchClear,
                iconSize: 16,
                visualDensity: VisualDensity.compact,
                style: isAndroid(context)
                    ? IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.padded,
                      )
                    : null,
                icon: AppIcons.close,
                onPressed: () => widget.onChanged(''),
              ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
        contentPadding: EdgeInsets.symmetric(
          vertical: isAndroid(context) ? 15 : 8,
        ),
      ),
    );
  }
}

/// What the search found for [query], in place of the thread list.
class ThreadSearchResults extends StatelessWidget {
  const ThreadSearchResults({
    super.key,
    required this.query,
    required this.status,
    required this.hits,
    required this.onOpen,
    this.selectedId,
    this.bottomPadding = 0,
  });

  final String query;
  final ThreadSearchStatus status;
  final List<ThreadSearchHit> hits;
  final ValueChanged<ThreadSearchHit> onOpen;
  final String? selectedId;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    return switch (status) {
      ThreadSearchStatus.loading => const Padding(
        padding: EdgeInsets.all(16),
        child: Align(
          alignment: Alignment.topCenter,
          child: SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator.adaptive(strokeWidth: 2),
          ),
        ),
      ),
      ThreadSearchStatus.failed => _Note(context.l10n.chatWidgetsSearchFailed),
      _ when hits.isEmpty => _Note(
        context.l10n.chatWidgetsSearchNoChats(query.trim()),
      ),
      _ => ListView.builder(
        padding: EdgeInsets.fromLTRB(8, 0, 8, bottomPadding),
        itemCount: hits.length,
        itemBuilder: (context, index) {
          final hit = hits[index];
          return _HitRow(
            key: ValueKey('search-hit-${hit.id}'),
            hit: hit,
            selected: hit.id == selectedId,
            onTap: () => onOpen(hit),
          );
        },
      ),
    };
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Text(
      text,
      style: TextStyle(fontSize: 13, color: context.hermesColors.subtleText),
    ),
  );
}

class _HitRow extends StatelessWidget {
  const _HitRow({
    super.key,
    required this.hit,
    required this.selected,
    required this.onTap,
  });

  final ThreadSearchHit hit;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final subtle = context.hermesColors.subtleText;
    return SidebarRow(
      selected: selected,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (hit.branch) const BranchGlyph(),
              Expanded(
                child: branchTitled(
                  context,
                  branch: hit.branch,
                  title: hit.title,
                  child: Text(
                    hit.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                relativeTime(context.l10n, hit.updatedAt),
                style: TextStyle(fontSize: 11, color: subtle),
              ),
            ],
          ),
          if (hit.snippet.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(
                children: [
                  for (final part in hit.snippet)
                    TextSpan(
                      text: part.text,
                      style: part.match
                          ? TextStyle(
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                            )
                          : null,
                    ),
                ],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: subtle),
            ),
          ],
        ],
      ),
    );
  }
}
