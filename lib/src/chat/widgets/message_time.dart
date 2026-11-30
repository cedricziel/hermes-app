import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../theme/hermes_theme.dart';
import '../../theme/platform_chrome.dart';
import 'relative_time.dart';

/// The local time of a message, muted and quiet beside the text.
///
/// A screen reader reads the exact date and time instead of the short clock
/// time, and on a desktop platform a pointer gets it on hover. Nothing is
/// drawn for a message without a timestamp; the caller leaves the widget out
/// then.
class ChatMessageTime extends StatelessWidget {
  const ChatMessageTime({
    super.key,
    required this.time,
    this.textAlign = TextAlign.start,
  });

  final DateTime time;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final exact = exactTimeLabel(l10n, time);
    final style = Theme.of(context).textTheme.labelSmall
        ?.copyWith(color: context.hermesColors.subtleText);
    final label = Semantics(
      label: exact,
      excludeSemantics: true,
      child: Text(
        clockTimeLabel(l10n, time),
        textAlign: textAlign,
        style: style,
      ),
    );
    if (isTouchPlatform(context)) return label;
    return Tooltip(
      message: exact,
      // The label above is the one exact time a screen reader reads; a tooltip
      // would otherwise make it read twice.
      excludeFromSemantics: true,
      waitDuration: const Duration(milliseconds: 400),
      child: label,
    );
  }
}
