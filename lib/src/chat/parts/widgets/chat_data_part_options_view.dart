import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../../files/widgets/safe_path_text.dart' show wellFormedText;
import '../../../theme/app_icons.dart';
import '../../../theme/hermes_theme.dart';
import '../chat_data_part.dart';
import 'chat_data_part_frame.dart';

/// An options part: a question and its choices.
///
/// A tap sends the option's label through [onSend] once and turns the part
/// into a read-only receipt of that label. Without a send callback the choices
/// are drawn disabled with a line saying why, so nothing is ever sent by the
/// part itself.
class ChatDataPartOptionsView extends StatefulWidget {
  const ChatDataPartOptionsView({
    super.key,
    required this.part,
    this.onSend,
    this.initialChoice,
  });

  final ChatOptionsPart part;

  /// Sends the choice as a normal message; null draws the choices disabled.
  final ValueChanged<String>? onSend;

  /// A label this part already sent, for the catalog and a rebuilt part. The
  /// live chat never passes one: a choice lives as long as the part does.
  final String? initialChoice;

  @override
  State<ChatDataPartOptionsView> createState() =>
      _ChatDataPartOptionsViewState();
}

class _ChatDataPartOptionsViewState extends State<ChatDataPartOptionsView> {
  /// The label this part already sent. It lives as long as the part does, so a
  /// rebuild is a receipt and the choices are never offered twice.
  String? _chosen;

  @override
  void initState() {
    super.initState();
    _chosen = widget.initialChoice;
  }

  void _choose(ChatDataOption option) {
    final onSend = widget.onSend;
    if (onSend == null || _chosen != null) return;
    setState(() => _chosen = option.label);
    onSend(option.label);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final part = widget.part;
    final chosen = _chosen;
    final options = [
      for (final option in part.options)
        if (option.label.isNotEmpty) option,
    ];
    return ChatDataPartFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (part.prompt.isNotEmpty)
            Text(
              wellFormedText(part.prompt),
              style: theme.textTheme.bodyMedium!.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          if (chosen != null)
            Padding(
              padding: EdgeInsets.only(top: part.prompt.isEmpty ? 0 : 8),
              child: _Receipt(label: chosen),
            )
          else ...[
            for (final option in options)
              Padding(
                padding: EdgeInsets.only(
                  top: part.prompt.isEmpty && option == options.first ? 0 : 8,
                ),
                child: OutlinedButton(
                  onPressed: widget.onSend == null
                      ? null
                      : () => _choose(option),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(wellFormedText(option.label)),
                      if (option.description.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            wellFormedText(option.description),
                            style: chatDataPartCaption(context),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (options.isNotEmpty && widget.onSend == null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  l10n.chatDataPartOptionsUnavailable,
                  style: chatDataPartCaption(context),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// The label the user already sent, read-only.
class _Receipt extends StatelessWidget {
  const _Receipt({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label: '${wellFormedText(label)}, ${l10n.chatDataPartOptionsSent}',
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppIcon(
              AppIcons.checkCircleFilled,
              size: 16,
              color: context.hermesColors.success,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    wellFormedText(label),
                    style: theme.textTheme.bodyMedium,
                  ),
                  Text(
                    l10n.chatDataPartOptionsSent,
                    style: chatDataPartCaption(context),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
