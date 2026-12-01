import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';

import '../../theme/app_icons.dart';
import '../../theme/hermes_theme.dart';
import '../queued_prompt.dart';
import '../../widgets/named_icon_button.dart';
import '../../widgets/disclosure_tile.dart';

/// Queued and uncertain prompts above the composer. [onSendNow] sends the
/// first unsent entry; restored queues require one explicit send per entry.
/// A locked view hides payloads, and uncertain entries cannot use this control.
class QueuedPrompts extends StatelessWidget {
  const QueuedPrompts({
    super.key,
    required this.prompts,
    required this.onRemove,
    this.onSendNow,
    this.onInspect,
    this.reviewRequired = false,
    this.available = true,
    this.locked = false,
    this.storageError,
    this.busy = false,
    this.initiallyExpanded = false,
  });

  final List<QueuedPrompt> prompts;
  final ValueChanged<QueuedPrompt> onRemove;
  final VoidCallback? onSendNow;
  final VoidCallback? onInspect;
  final bool reviewRequired;
  final bool available;
  final bool locked;
  final String? storageError;
  final bool busy;
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    if (locked) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Text(context.l10n.chatWidgetsQueueLocked),
      );
    }
    if (prompts.isEmpty &&
        !busy &&
        storageError == null &&
        available &&
        !reviewRequired) {
      return const SizedBox.shrink();
    }
    final attention =
        onSendNow != null ||
        reviewRequired ||
        !available ||
        storageError != null ||
        prompts.any((p) => p.uncertain);
    final l10n = context.l10n;
    final label = busy
        ? l10n.chatWidgetsQueueQueueing
        : reviewRequired
        ? l10n.chatWidgetsQueueReview
        : onSendNow != null
        ? l10n.chatWidgetsQueuePausedCount(prompts.length)
        : attention
        ? l10n.chatWidgetsQueueAttention
        : l10n.chatWidgetsQueueCount(prompts.length);
    final preview = !attention && !busy && prompts.isNotEmpty
        ? ' · ${_label(prompts.first)}'
        : '';
    return Material(
      type: MaterialType.transparency,
      child: DisclosureTile(
        // A newly recovered/uncertain queue must reveal its explanation even
        // if the ordinary queue was previously collapsed by the user.
        key: ValueKey(attention),
        dense: true,
        minTileHeight: 44,
        tilePadding: const EdgeInsets.only(left: 10, right: 4),
        initiallyExpanded: attention || initiallyExpanded,
        title: Text(
          '$label$preview',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: context.hermesColors.subtleText),
        ),
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight:
                  ((MediaQuery.sizeOf(context).height -
                              MediaQuery.viewInsetsOf(context).bottom) *
                          0.25)
                      .clamp(48.0, 200.0),
            ),
            child: SingleChildScrollView(child: _details(context)),
          ),
        ],
      ),
    );
  }

  Widget _details(BuildContext context) {
    final subtle = context.hermesColors.subtleText;
    final uncertain = prompts.any((prompt) => prompt.uncertain);
    final onSendNow =
        available && !busy && !(prompts.firstOrNull?.uncertain ?? false)
        ? this.onSendNow
        : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // A Wrap, not a Row: at large text sizes the German label and the
          // send button do not fit one line on a 320 pt phone, and the button
          // moves under the label instead of overflowing the card.
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                busy
                    ? context.l10n.chatWidgetsQueueSaving
                    : reviewRequired
                    ? context.l10n.chatWidgetsQueueRecovered
                    : onSendNow == null
                    ? context.l10n.chatWidgetsQueueWaiting
                    : context.l10n.chatWidgetsQueuePaused,
                style: TextStyle(color: subtle),
              ),
              if (onSendNow != null)
                TextButton.icon(
                  onPressed: onSendNow,
                  icon: const AppIcon(AppIcons.sendOutlined),
                  label: Text(
                    reviewRequired
                        ? context.l10n.chatWidgetsQueueSendNext
                        : context.l10n.chatWidgetsQueueSendNow,
                  ),
                ),
            ],
          ),
          if (!available)
            Text(context.l10n.chatWidgetsQueueOriginalUnavailable),
          if (storageError != null) Text(storageError!),
          if (uncertain) ...[
            Text(context.l10n.chatWidgetsQueueOutcomeUnknown),
            Text(context.l10n.chatWidgetsQueueOutcomeUnknownDetail),
            if (onInspect != null)
              TextButton(
                onPressed: onInspect,
                child: Text(context.l10n.chatWidgetsQueueInspect),
              ),
          ],
          for (final prompt in prompts)
            Row(
              children: [
                AppIcon(AppIcons.schedule, size: 16, color: subtle),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _label(prompt),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (prompt.attachmentCount > 0 && prompt.text.isNotEmpty) ...[
                  AppIcon(AppIcons.attach, size: 16, color: subtle),
                  Text(
                    '${prompt.attachmentCount}',
                    style: TextStyle(color: subtle),
                  ),
                ],
                NamedIconButton(
                  label: context.l10n.chatWidgetsQueueRemove(_label(prompt)),
                  tooltip: context.l10n.chatWidgetsQueueRemoveTooltip,
                  visualDensity: VisualDensity.compact,
                  icon: AppIcons.close,
                  iconSize: 18,
                  onPressed: busy || prompt.submitting
                      ? null
                      : () => onRemove(prompt),
                ),
              ],
            ),
        ],
      ),
    );
  }

  static String _label(QueuedPrompt prompt) =>
      (prompt.displayText ?? prompt.text).isNotEmpty
      ? prompt.displayText ?? prompt.text
      : prompt.attachmentNames.join(', ');
}
