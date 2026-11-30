import 'package:material_ui/material_ui.dart';

import '../../../files/widgets/safe_path_text.dart' show wellFormedText;
import '../chat_data_part.dart';
import 'chat_data_part_frame.dart';
import '../../widgets/link_preview_card.dart';

/// A card part: a titled body with optional facts and a page.
class ChatDataPartCardView extends StatelessWidget {
  const ChatDataPartCardView({super.key, required this.part, this.onOpenLink});

  final ChatCardPart part;

  /// Opens a web address from the card's link; null leaves it inert.
  final ValueChanged<Uri>? onOpenLink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final link = part.link;
    return ChatDataPartFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (part.title.isNotEmpty)
            Text(
              wellFormedText(part.title),
              style: theme.textTheme.bodyMedium!.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          if (part.body.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(top: part.title.isEmpty ? 0 : 4),
              child: Text(
                wellFormedText(part.body),
                style: theme.textTheme.bodyMedium,
              ),
            ),
          if (part.facts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final fact in part.facts)
                    ChatDataPartFactRow(
                      label: wellFormedText(fact.label),
                      value: wellFormedText(fact.value),
                      stretch: true,
                    ),
                ],
              ),
            ),
          if (link != null && (link.url.isNotEmpty || link.title.isNotEmpty))
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: LinkPreviewCard(
                address: link.url,
                title: link.title,
                excerpt: link.description,
                onOpen: onOpenLink,
              ),
            ),
        ],
      ),
    );
  }
}
