import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';

import '../../widgets/disclosure_tile.dart';
import 'reaction_state.dart';

class MessageReactionCard extends StatelessWidget {
  const MessageReactionCard({
    super.key,
    required this.reactions,
    this.initiallyOpen = false,
    this.onDetails,
  });
  final List<ReportedReaction>? reactions;
  final bool initiallyOpen;
  final VoidCallback? onDetails;
  @override
  Widget build(BuildContext context) {
    final values = reactions;
    if (values == null) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Text(context.l10n.chatReactionsUnavailable),
      );
    }
    if (values.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(
            spacing: 8,
            children: [
              for (final value in values)
                Text('${value.emoji} · ${value.author}'),
            ],
          ),
        ),
        DisclosureTile(
          dense: true,
          title: Text(context.l10n.chatReactionsTitle),
          initiallyExpanded: initiallyOpen,
          onExpansionChanged: (open) {
            if (open) onDetails?.call();
          },
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final value in values)
                        SelectableText(
                          context.l10n.chatReactionsAuthor(value.author),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class SessionAcknowledgementCard extends StatelessWidget {
  const SessionAcknowledgementCard({
    super.key,
    required this.acknowledgement,
    this.initiallyOpen = false,
    this.onDetails,
  });
  final SessionAcknowledgement? acknowledgement;
  final bool initiallyOpen;
  final VoidCallback? onDetails;
  @override
  Widget build(BuildContext context) => acknowledgement == null
      ? const SizedBox.shrink()
      : DisclosureTile(
          dense: true,
          title: Text(context.l10n.chatReactionsAcknowledgementTitle),
          initiallyExpanded: initiallyOpen,
          onExpansionChanged: (open) {
            if (open) onDetails?.call();
          },
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(context.l10n.chatReactionsAcknowledgementBody),
            ),
          ],
        );
}
