import 'package:material_ui/material_ui.dart';

import '../../theme/hermes_theme.dart';

/// The heading that opens a new local calendar day in the transcript: a line
/// on each side and Today, Yesterday, or the day's localized date.
///
/// It is a single semantics node and reads as a heading, so a screen reader
/// can jump between days. The label is measured inside a [Flexible], so a
/// long date at a large text size wraps instead of overflowing.
class ChatDaySeparator extends StatelessWidget {
  const ChatDaySeparator({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rule = theme.colorScheme.outlineVariant;
    return Semantics(
      container: true,
      header: true,
      label: label,
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Expanded(child: Divider(height: 1, color: rule)),
              Flexible(
                flex: 0,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: context.hermesColors.subtleText,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              Expanded(child: Divider(height: 1, color: rule)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The local day a timestamp falls on, as a number of days since the epoch in
/// the device's current time zone: two times on the same local day share it
/// whatever their UTC offset, and a 23- or 25-hour day across a clock change
/// still counts as one.
int localDayOf(DateTime time) {
  final at = time.toLocal();
  return DateTime.utc(at.year, at.month, at.day).millisecondsSinceEpoch ~/
      Duration.millisecondsPerDay;
}

/// Whether [current] opens a local calendar day after [previous]. A missing
/// previous time never opens one: the first day of a chat has no separator.
bool startsNewLocalDay(DateTime? current, DateTime? previous) {
  if (current == null || previous == null) return false;
  return localDayOf(current) != localDayOf(previous);
}
