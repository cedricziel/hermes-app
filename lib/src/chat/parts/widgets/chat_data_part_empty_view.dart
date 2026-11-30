import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/hermes_theme.dart';
import 'chat_data_part_frame.dart';

/// The state of a part that is valid but holds nothing to draw, and the
/// registry's last resort when nothing else takes it.
class ChatDataPartEmptyView extends StatelessWidget {
  const ChatDataPartEmptyView({super.key});

  @override
  Widget build(BuildContext context) {
    return ChatDataPartFrame(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          AppIcon(
            AppIcons.info,
            size: 16,
            color: context.hermesColors.subtleText,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              context.l10n.chatDataPartEmpty,
              style: chatDataPartCaption(context),
            ),
          ),
        ],
      ),
    );
  }
}
