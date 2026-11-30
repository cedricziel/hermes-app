import 'package:material_ui/material_ui.dart';

import '../../widgets/link_preview_card.dart';
import '../chat_data_part.dart';

/// A link part: one page, shown with the app's page-link card so only a safe
/// `http` or `https` address with no credentials ever opens.
class ChatDataPartLinkView extends StatelessWidget {
  const ChatDataPartLinkView({super.key, required this.part, this.onOpenLink});

  final ChatLinkPart part;
  final ValueChanged<Uri>? onOpenLink;

  @override
  Widget build(BuildContext context) {
    return LinkPreviewCard(
      address: part.link.url,
      title: part.link.title,
      excerpt: part.link.description,
      onOpen: onOpenLink,
    );
  }
}
