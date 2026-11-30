import 'package:material_ui/material_ui.dart';

import '../../../files/widgets/safe_path_text.dart' show wellFormedText;
import '../../../theme/hermes_theme.dart';

/// The chrome every structured result shares: a quiet card that sits under the
/// tool call it came from, without competing with the call's own card.
class ChatDataPartFrame extends StatelessWidget {
  const ChatDataPartFrame({
    super.key,
    required this.child,
    this.semanticsLabel,
    this.padding = const EdgeInsets.all(12),
  });

  final Widget child;
  final String? semanticsLabel;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.25),
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(padding: padding, child: child),
    );
    final label = semanticsLabel;
    return label == null
        ? card
        : Semantics(container: true, label: label, child: card);
  }
}

/// The muted line a part uses for its own companion text.
TextStyle chatDataPartCaption(BuildContext context) =>
    Theme.of(context).textTheme.labelSmall!
        .copyWith(color: context.hermesColors.subtleText);

/// A label/value pair, used by cards and facts parts.
class ChatDataPartFactRow extends StatelessWidget {
  const ChatDataPartFactRow({
    super.key,
    required this.label,
    required this.value,
    this.stretch = false,
  });

  final String label;
  final String value;

  /// Whether the value takes the remaining width (a card's facts) instead of
  /// sitting at the end of a short row.
  final bool stretch;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labelText = Text(
      wellFormedText(label),
      style: chatDataPartCaption(context),
    );
    final valueText = Text(
      wellFormedText(value),
      style: theme.textTheme.bodySmall,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: stretch
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 96, child: labelText),
                const SizedBox(width: 8),
                Expanded(child: valueText),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(child: labelText),
                const SizedBox(width: 12),
                Flexible(
                  flex: 2,
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: valueText,
                  ),
                ),
              ],
            ),
    );
  }
}
