import '../../../l10n/l10n.dart';

/// How long a reply took, from [startedAt] to [finishedAt], or null when the
/// pair cannot describe a span: either time is missing, or the finish is
/// before the start (a clock that moved backwards). A pair of the same instant
/// is zero, not null, and reads as "under a second".
///
/// Compared as instants, so a local finish time and a UTC start time of the
/// same turn give the same answer.
Duration? replyTook(DateTime? startedAt, DateTime? finishedAt) {
  if (startedAt == null || finishedAt == null) return null;
  final took = finishedAt.difference(startedAt);
  return took.isNegative ? null : took;
}

/// [took] as the action row's muted fragment: "took under a second",
/// "took 1 second", "took 1 minute 5 seconds", "took 2 hours". The smaller
/// unit is left out when it is zero, as the app's other compact durations do.
String formatReplyDuration(AppLocalizations l10n, Duration took) {
  final seconds = took.inSeconds;
  if (seconds < 1) return l10n.chatWidgetsReplyTookUnderSecond;
  if (seconds < 60) return l10n.chatWidgetsReplyTookSeconds(seconds);
  final minutes = took.inMinutes;
  if (minutes < 60) {
    final rest = seconds % 60;
    return rest == 0
        ? l10n.chatWidgetsReplyTookMinutes(minutes)
        : l10n.chatWidgetsReplyTookMinutesSeconds(minutes, rest);
  }
  final hours = took.inHours;
  final rest = minutes % 60;
  return rest == 0
      ? l10n.chatWidgetsReplyTookHours(hours)
      : l10n.chatWidgetsReplyTookHoursMinutes(hours, rest);
}
