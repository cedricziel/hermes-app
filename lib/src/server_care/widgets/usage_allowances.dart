import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../theme/app_icons.dart';
import '../../theme/hermes_theme.dart';
import '../../widgets/grouped_action_row.dart';
import '../../widgets/grouped_list.dart';
import '../usage_allowances.dart';
import 'usage_format.dart';

/// The plan's name over the allowance rows, or null for a plan without one.
String allowancePlanHeader(AppLocalizations l10n, String? plan) =>
    plan == null || plan.isEmpty
    ? l10n.serverCareUsageAllowances
    : l10n.serverCareUsageAllowancesOnPlan(plan);

/// "Today", "This week", "This month", "Large models" for the ids Hermes
/// names, else the server's own title, else the id.
String allowanceTitle(AppLocalizations l10n, UsageAllowance allowance) =>
    switch (allowance.label) {
      'day' => l10n.serverCareUsageAllowancesDay,
      'week' => l10n.serverCareUsageAllowancesWeek,
      'month' => l10n.serverCareUsageAllowancesMonth,
      'top_tier' => l10n.serverCareUsageAllowancesTopTier,
      _ => allowance.title ?? allowance.label,
    };

/// The detail under a failed allowance read: Hermes' own words, except a
/// machine code such as `insufficient_scope`, which is not UI copy and falls
/// back to the generic line.
String allowanceFailureDetail(AppLocalizations l10n, String? message) {
  final text = message?.trim();
  if (text == null || text.isEmpty || _isMachineCode(text)) {
    return l10n.serverCareUsageAllowancesFailedDetail;
  }
  return text;
}

/// A token with no whitespace at all — what a gateway sends in `error`/`code`
/// (`insufficient_scope`, `INSUFFICIENT_SCOPE`, `forbidden`), never a sentence
/// to show. A message with one space is Hermes' own words and is kept.
bool _isMachineCode(String text) =>
    !text.contains(RegExp(r'\s')) &&
    RegExp(r'^[A-Za-z][A-Za-z0-9_.:-]*$').hasMatch(text);

/// The section's rows when the read failed, or the empty plan's row.
///
/// A section beside the chart: one bar per allowance of a usage-window plan,
/// how much of it is used and when it refills, then the switch that lets paid
/// models continue on credits. Models and callbacks only: the page owns the
/// read, the confirmation and the write.
class UsageAllowancesSection extends StatelessWidget {
  const UsageAllowancesSection({
    super.key,
    this.plan,
    this.failure,
    this.onRetry,
    this.keepGoingBusy = false,
    this.keepGoingFailure,
    this.onKeepGoing,
    this.now,
  });

  /// The plan to draw; null when the read failed (then [failure] says why).
  final UsageAllowances? plan;

  /// The reason under the failed row; the section is not drawn when the plan
  /// and this are both null.
  final String? failure;

  /// Tries the read again; null hides the button.
  final VoidCallback? onRetry;

  final bool keepGoingBusy;
  final UsageAllowanceToggleOutcome? keepGoingFailure;

  /// Called with the position the person asked for, after the page asked.
  final ValueChanged<bool>? onKeepGoing;

  /// The instant reset times are measured from; the clock when null.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final plan = this.plan;
    final failure = this.failure;
    if (plan == null && failure == null) return const SizedBox.shrink();
    final rows = <Widget>[
      if (plan != null)
        if (plan.allowances.isEmpty)
          GroupedRow(
            title: l10n.serverCareUsageAllowancesEmptyTitle,
            subtitle: l10n.serverCareUsageAllowancesEmptyDetail,
            titleMaxLines: null,
            subtitleMaxLines: 3,
          )
        else
          for (final allowance in plan.allowances)
            _AllowanceRow(allowance: allowance, plan: plan, now: now),
      if (plan == null)
        GroupedActionRow(
          title: l10n.serverCareUsageAllowancesFailed,
          icon: AppIcons.error,
          onPressed: onRetry,
          status: GroupedActionStatus(
            phase: GroupedActionPhase.failed,
            text: failure!,
            buttons: [
              if (onRetry != null)
                GroupedActionButton(
                  label: l10n.serverCareTryAgain,
                  onPressed: onRetry,
                ),
            ],
          ),
        ),
      if (plan?.keepGoingOnCredits case final enabled?)
        GroupedSwitchRow(
          key: const Key('usage-allowances-keep-going'),
          title: l10n.serverCareUsageAllowancesKeepGoing,
          subtitle: l10n.serverCareUsageAllowancesKeepGoingSubtitle,
          subtitleMaxLines: 3,
          value: enabled,
          onChanged: keepGoingBusy
              ? null
              : onKeepGoing == null
              ? null
              : (next) => onKeepGoing!(next),
          caption: keepGoingBusy
              ? enabled
                    ? l10n.serverCareUsageAllowancesKeepGoingTurningOff
                    : l10n.serverCareUsageAllowancesKeepGoingTurningOn
              : null,
          error: keepGoingFailure == null
              ? null
              : switch (keepGoingFailure!) {
                  UsageAllowanceToggleOutcome.needsApproval =>
                    l10n.serverCareUsageAllowancesKeepGoingNeedsApproval,
                  UsageAllowanceToggleOutcome.unsupported =>
                    l10n.serverCareUsageAllowancesKeepGoingUnsupported,
                  // A lost or unreadable answer does not say the change did
                  // not happen: it may have landed while the switch stays put.
                  UsageAllowanceToggleOutcome.offline ||
                  UsageAllowanceToggleOutcome.unreadable =>
                    l10n.serverCareUsageAllowancesKeepGoingUnconfirmed,
                  _ => l10n.serverCareUsageAllowancesKeepGoingFailed,
                },
        ),
    ];
    return GroupedSection(
      key: const Key('usage-allowances'),
      header: allowancePlanHeader(l10n, plan?.plan),
      footer: plan != null && plan.allowances.isNotEmpty
          ? l10n.serverCareUsageAllowancesFooter
          : null,
      children: rows,
    );
  }
}

class _AllowanceRow extends StatelessWidget {
  const _AllowanceRow({required this.allowance, required this.plan, this.now});

  final UsageAllowance allowance;
  final UsageAllowances plan;
  final DateTime? now;

  /// The caption under the title: the pause, an exhausted large-model
  /// allowance, or when the allowance refills. A passed instant is said so: a
  /// stale payload must not read as "soon".
  String _caption(
    AppLocalizations l10n,
    String? resets, {
    required bool passed,
  }) {
    if (plan.isPaused) {
      return plan.paymentPastDue
          ? l10n.serverCareUsageAllowancesPausedPayment
          : l10n.serverCareUsageAllowancesPaused;
    }
    if (allowance.topTierOnly && allowance.isExhausted) {
      return switch (plan.creditsPay) {
        true => l10n.serverCareUsageAllowancesLargeCredits,
        false => l10n.serverCareUsageAllowancesLargePaused,
        // An older server that does not say: absence is a sentence, not a
        // definite "paused".
        null => l10n.serverCareUsageAllowancesLargeUnknown,
      };
    }
    if (passed) return l10n.serverCareUsageAllowancesResetPassed;
    return switch (resets) {
      null => l10n.serverCareUsageAllowancesResetUnknown,
      '' => l10n.serverCareUsageAllowancesResetsSoon,
      final duration => l10n.serverCareUsageAllowancesResetsIn(duration),
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final metrics = GroupedMetrics.of(context);
    final scheme = Theme.of(context).colorScheme;
    final colors = context.hermesColors;
    final used = allowance.usedFraction;
    final resetsAt = allowance.resetsAt;
    final passed = allowanceResetPassed(resetsAt, now: now);
    // A missing instant is "not reported", never the "soon" of an instant
    // under a minute away.
    final duration = resetsAt == null || passed
        ? null
        : formatAllowanceResetDuration(l10n, resetsAt, now: now);
    final resets = _caption(l10n, duration, passed: passed);
    final usedText = used == null
        ? l10n.serverCareUsageAllowancesNotReported
        : l10n.serverCareUsageAllowancesUsed(formatUsedPercent(l10n, used));
    // A used-up allowance keeps the reset sentence, after the words that say
    // what happened: "Used up · Resets in 5h".
    final caption =
        allowance.isExhausted && !plan.isPaused && !allowance.topTierOnly
        ? '${l10n.serverCareUsageAllowancesUsedUp} · $resets'
        : resets;
    final title = allowanceTitle(l10n, allowance);
    final tone = switch (allowance.style) {
      UsageAllowanceStyle.ok => colors.success,
      UsageAllowanceStyle.warning => colors.warning,
      UsageAllowanceStyle.danger => scheme.error,
      UsageAllowanceStyle.unknown => scheme.primary,
    };
    final large =
        MediaQuery.textScalerOf(context).scale(metrics.titleSize) >
        metrics.titleSize;
    final value = Text(
      usedText,
      textAlign: TextAlign.end,
      style: TextStyle(
        fontSize: metrics.titleSize,
        color: allowance.isExhausted && !plan.isPaused
            ? scheme.error
            : scheme.onSurface,
      ),
    );
    return Semantics(
      container: true,
      label: l10n.serverCareUsageAllowancesRowSpoken(title, usedText, caption),
      child: ExcludeSemantics(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: metrics.rowMinHeight),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: metrics.rowPadding,
              vertical: metrics.rowVerticalPadding + 4,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (large) ...[
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: metrics.titleSize,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  value,
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontSize: metrics.titleSize,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      value,
                    ],
                  ),
                const SizedBox(height: 2),
                Text(
                  caption,
                  style: TextStyle(
                    fontSize: metrics.subtitleSize,
                    color: plan.isPaused ? colors.warning : colors.subtleText,
                  ),
                ),
                if (used != null) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: used,
                      minHeight: 4,
                      color: tone,
                      backgroundColor: scheme.outlineVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
