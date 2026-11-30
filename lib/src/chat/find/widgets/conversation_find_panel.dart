import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/focus_ring.dart';
import '../../../widgets/named_icon_button.dart';
import '../../chat_models.dart';
import '../conversation_find.dart';

/// Find in Conversation over the open chat: a query field, the matching
/// messages with a short snippet and their author, how many there are, and
/// next/previous. Picking a hit asks for that message ([onJump]); it never
/// reads history or sends the query anywhere.
class ConversationFindPanel extends StatefulWidget {
  const ConversationFindPanel({
    super.key,
    required this.messages,
    required this.onJump,
    required this.onClose,
    this.olderMessagesNotLoaded = false,
    this.historyNotLoaded = false,
    this.initialQuery = '',
  });

  /// The messages the open chat has loaded; nothing else is searched.
  final List<ChatMessage> messages;

  /// Scrolls the transcript to the message with this id.
  final ValueChanged<String> onJump;

  final VoidCallback onClose;

  /// Whether the chat holds older messages that are not loaded, so the panel
  /// says what it cannot reach.
  final bool olderMessagesNotLoaded;

  /// Whether the chat's own messages have not loaded (a first page still on
  /// its way, or one that failed), so the surface says there is nothing to
  /// search yet instead of "No matches".
  final bool historyNotLoaded;

  /// What the field holds when it opens; the catalog shows a search without
  /// typing into it.
  final String initialQuery;

  @override
  State<ConversationFindPanel> createState() => _ConversationFindPanelState();
}

class _ConversationFindPanelState extends State<ConversationFindPanel> {
  late final _text = TextEditingController(text: widget.initialQuery);
  final _focus = FocusNode();

  /// The hit next/previous last reached; -1 until one is reached.
  var _active = -1;

  /// The query as last searched. The field's controller holds the same text;
  /// this is what a search is keyed by.
  late String _query;

  /// The last search, kept while nothing it read has changed: a reply that
  /// streams into the chat rebuilds this panel per chunk, and collapsing and
  /// lowercasing every loaded message each time would be wasted work.
  late ConversationFindResults _results;
  late Object _resultsKey;

  @override
  void initState() {
    super.initState();
    _query = widget.initialQuery;
    _results = findInConversation(widget.messages, _query);
    _resultsKey = _key();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  /// What a search depends on: the query and the messages' text. The list is
  /// mutable and a streaming reply grows its last message, so the last
  /// message's identity and the length of its text are part of it.
  Object _key() {
    final last = widget.messages.isEmpty ? null : widget.messages.last;
    return Object.hash(
      _query,
      widget.messages.length,
      last,
      last?.content.length,
      last?.sealedProse.length,
    );
  }

  ConversationFindResults _current() {
    final key = _key();
    if (key != _resultsKey) {
      _resultsKey = key;
      _results = findInConversation(widget.messages, _query);
    }
    return _results;
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// A new query starts over at the next hit. The field owns its text and
  /// caret, so this leaves them alone: rewriting the value would jump the
  /// caret to the end and cancel an input method's composition.
  void _search(String query) {
    if (query == _query) return;
    setState(() {
      _query = query;
      _active = -1;
    });
  }

  void _move(int step, ConversationFindResults results) {
    if (results.isEmpty) return;
    final next = _active < 0
        ? (step > 0 ? 0 : results.count - 1)
        : (_active + step) % results.count;
    setState(() => _active = next);
    widget.onJump(results.hits[next].messageId);
  }

  void _pick(int index, ConversationFindResults results) {
    setState(() => _active = index);
    widget.onJump(results.hits[index].messageId);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final results = _current();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // A shrinking result list (a message sent, a re-read) leaves the index
    // past the end; the label still reads, the jump only happens on a tap.
    final active = _active < results.count ? _active : results.count - 1;
    // The notes and the hits scroll together under the field, in the room the
    // transcript column has left: with the keyboard up a small phone gives the
    // panel little, and a fixed list would push the column past its bounds.
    final rows = [
      if (widget.olderMessagesNotLoaded)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Text(
            l10n.chatFindOlderNotLoaded,
            key: const Key('conversation-find-older-note'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      for (var index = 0; index < results.count; index++)
        _HitRow(
          key: ValueKey('conversation-find-hit-$index'),
          hit: results.hits[index],
          active: index == active,
          onTap: () => _pick(index, results),
        ),
    ];
    final list = ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 240),
      child: ListView(
        key: const Key('conversation-find-results'),
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        children: rows,
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) => CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
        },
        child: Material(
          color: scheme.surface,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const Key('conversation-find-field'),
                            controller: _text,
                            focusNode: _focus,
                            onChanged: _search,
                            onSubmitted: (_) => _move(1, results),
                            textInputAction: TextInputAction.search,
                            style: theme.textTheme.bodyMedium,
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: l10n.chatFindField,
                              prefixIcon: AppIcon(
                                AppIcons.search,
                                size: 18,
                                color: scheme.onSurfaceVariant,
                              ),
                              prefixIconConstraints: const BoxConstraints(
                                minWidth: 36,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 8,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        NamedIconButton(
                          key: const Key('conversation-find-close'),
                          label: l10n.chatFindClose,
                          icon: AppIcons.close,
                          onPressed: widget.onClose,
                        ),
                      ],
                    ),
                    if (results.searching) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                results.isEmpty
                                    ? widget.historyNotLoaded
                                          ? l10n.chatFindHistoryNotLoaded
                                          : l10n.chatFindEmpty
                                    : l10n.chatFindCount(results.count),
                                key: const Key('conversation-find-count'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                          NamedIconButton(
                            key: const Key('conversation-find-previous'),
                            label: l10n.chatFindPrevious,
                            icon: AppIcons.expandLess,
                            onPressed: results.isEmpty
                                ? null
                                : () => _move(-1, results),
                          ),
                          NamedIconButton(
                            key: const Key('conversation-find-next'),
                            label: l10n.chatFindNext,
                            icon: AppIcons.expandMore,
                            onPressed: results.isEmpty
                                ? null
                                : () => _move(1, results),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              // Only a bounded column can shrink this; the catalog's frame
              // leaves the height open, where the list keeps its 240 pt cap.
              if (rows.isNotEmpty)
                if (constraints.maxHeight.isFinite)
                  Flexible(child: list)
                else
                  list,
              const Divider(height: 1),
            ],
          ),
        ),
      ),
    );
  }
}

class _HitRow extends StatelessWidget {
  const _HitRow({
    super.key,
    required this.hit,
    required this.active,
    required this.onTap,
  });

  final ConversationFindHit hit;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final author = hit.role == ChatRole.user
        ? l10n.chatFindAuthorYou
        : l10n.chatFindAuthorAssistant;
    return Semantics(
      button: true,
      label: '$author: ${hit.snippet}',
      onTap: onTap,
      excludeSemantics: true,
      child: FocusRing(
        radius: 6,
        ownFocus: true,
        child: InkWell(
          onTap: onTap,
          child: Container(
            color: active ? scheme.surfaceContainerHighest : null,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  author,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Text(hit.snippet, maxLines: 2, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
