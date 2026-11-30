import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../../files/widgets/safe_path_text.dart' show wellFormedText;
import '../../../theme/app_icons.dart';
import '../../../theme/hermes_theme.dart';
import '../../report_chat_bug.dart';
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
    this.onChosen,
  });

  final ChatOptionsPart part;

  /// Sends the choice as a normal message and reports whether it was
  /// accepted; null draws the choices disabled.
  final ChatPartSend? onSend;

  /// A label this part already sent, read from the chat's receipts when the
  /// part is rebuilt, or given by the catalog.
  final String? initialChoice;

  /// Told once when a choice was sent, so the chat keeps the receipt.
  final ValueChanged<String>? onChosen;

  @override
  State<ChatDataPartOptionsView> createState() =>
      _ChatDataPartOptionsViewState();
}

class _ChatDataPartOptionsViewState extends State<ChatDataPartOptionsView> {
  /// The label this part sent. The chat's receipt gives it back after the row
  /// is rebuilt, so the choices are never offered twice for one chat.
  String? _chosen;

  /// A choice is on its way to the chat; a second tap is ignored and the
  /// buttons are off until the answer.
  var _sending = false;

  @override
  void initState() {
    super.initState();
    _chosen = widget.initialChoice;
  }

  @override
  void didUpdateWidget(ChatDataPartOptionsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final chosen = widget.initialChoice;
    if (chosen != null && chosen != _chosen) _chosen = chosen;
  }

  /// A label that reads as a slash command cannot go out as a message: the
  /// composer would run it as a command (or, in a window, send it as text),
  /// so it is refused on every surface.
  static bool _sendable(ChatDataOption option) =>
      !option.label.trimLeft().startsWith('/');

  Future<void> _choose(ChatDataOption option) async {
    final onSend = widget.onSend;
    if (onSend == null || _chosen != null || _sending || !_sendable(option)) {
      return;
    }
    setState(() => _sending = true);
    var accepted = false;
    try {
      accepted = await onSend(option.label);
    } on Object catch (error, stack) {
      reportChatBug(error, stack, 'a structured result choice');
      accepted = false;
    }
    // The receipt is a claim that the message was sent, so it is written only
    // after the chat accepted it. It goes to the chat's store even when this
    // row was rebuilt meanwhile, so the next build starts read-only.
    if (accepted) widget.onChosen?.call(option.label);
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (accepted) _chosen = option.label;
    });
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
                  onPressed:
                      widget.onSend == null || _sending || !_sendable(option)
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
                      if (!_sendable(option))
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            l10n.chatDataPartOptionUnavailable,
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
