import 'package:flutter/widgets.dart';

import '../../telemetry/report_bug.dart';
import 'chat_data_part.dart';
import 'widgets/chat_data_part_card_view.dart';
import 'widgets/chat_data_part_empty_view.dart';
import 'widgets/chat_data_part_facts_view.dart';
import 'widgets/chat_data_part_link_view.dart';
import 'widgets/chat_data_part_options_view.dart';
import 'widgets/chat_data_part_progress_view.dart';
import 'widgets/chat_data_part_table_view.dart';

/// Builds the view of one part, or null when this entry does not draw it.
typedef ChatPartBuilder = Widget? Function(ChatDataPart part);

/// One entry of a [ChatPartRegistry]: the part type it serves and its view.
class ChatPartEntry {
  const ChatPartEntry({required this.type, required this.build});

  final String type;
  final ChatPartBuilder build;
}

/// What [ChatPartRegistry.build] made of a part.
class ChatPartRender {
  const ChatPartRender({this.view, this.fallback = false});

  /// The widget to draw, or null when nothing could be drawn.
  final Widget? view;

  /// Whether [view] is the registry's fallback rather than an entry's view.
  final bool fallback;
}

/// The part views, tried in order. The first entry whose type matches and whose
/// builder returns a widget wins; a builder that returns null or throws leaves
/// the next entry, then the fallback, in charge.
class ChatPartRegistry {
  const ChatPartRegistry({required this.entries, this.fallback});

  final List<ChatPartEntry> entries;

  /// Drawn when no entry takes the part; null draws nothing at all.
  final Widget Function()? fallback;

  ChatPartRender build(ChatDataPart part) {
    for (final entry in entries) {
      if (entry.type != part.type) continue;
      try {
        final view = entry.build(part);
        if (view != null) return ChatPartRender(view: view);
      } on Object catch (error, stack) {
        reportBug(error, stack, 'a chat data part');
        continue;
      }
    }
    final fallback = this.fallback;
    if (fallback == null) return const ChatPartRender();
    return ChatPartRender(view: fallback(), fallback: true);
  }
}

/// The views the app gives the six part types. [onSend] is the chat's normal
/// send path for a choice; without it the choices read as unavailable.
/// [onOpenLink] opens a web address; without it a link is inert.
ChatPartRegistry standardChatPartRegistry({
  ChatPartSend? onSend,
  ValueChanged<Uri>? onOpenLink,
  String? chosenLabel,
  ValueChanged<String>? onChosen,
  Key? optionsKey,
}) => ChatPartRegistry(
  entries: [
    ChatPartEntry(
      type: 'card',
      build: (part) => part is ChatCardPart && !part.isEmpty
          ? ChatDataPartCardView(part: part, onOpenLink: onOpenLink)
          : null,
    ),
    ChatPartEntry(
      type: 'facts',
      build: (part) => part is ChatFactsPart && part.rows.isNotEmpty
          ? ChatDataPartFactsView(part: part)
          : null,
    ),
    ChatPartEntry(
      type: 'table',
      build: (part) => part is ChatTablePart && !part.isEmpty
          ? ChatDataPartTableView(part: part)
          : null,
    ),
    ChatPartEntry(
      type: 'options',
      build: (part) =>
          part is ChatOptionsPart &&
              (part.prompt.isNotEmpty ||
                  part.options.any((option) => option.label.isNotEmpty))
          ? ChatDataPartOptionsView(
              key: optionsKey,
              part: part,
              onSend: onSend,
              initialChoice: chosenLabel,
              onChosen: onChosen,
            )
          : null,
    ),
    ChatPartEntry(
      type: 'progress',
      build: (part) => part is ChatProgressPart && !part.isEmpty
          ? ChatDataPartProgressView(part: part)
          : null,
    ),
    ChatPartEntry(
      type: 'link',
      build: (part) => part is ChatLinkPart && !part.isEmpty
          ? ChatDataPartLinkView(part: part, onOpenLink: onOpenLink)
          : null,
    ),
  ],
  fallback: ChatDataPartEmptyView.new,
);
