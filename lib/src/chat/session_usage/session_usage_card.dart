import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../l10n/l10n.dart';
import '../../widgets/disclosure_tile.dart';
import 'session_usage_controller.dart';
import 'usage_snapshot.dart';

class SessionUsageCard extends StatelessWidget {
  const SessionUsageCard({
    super.key,
    required this.controller,
    this.initiallyOpen = false,
  });
  final SessionUsageController controller;
  final bool initiallyOpen;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      if (!controller.shown) return const SizedBox.shrink();
      final l10n = context.l10n;
      final snapshot = controller.snapshot;
      final total = snapshot?.total;
      final title = total == null
          ? l10n.chatSessionUsageTitle
          : l10n.chatSessionUsageTitleTokens(
              MaterialLocalizations.of(context).formatDecimal(total),
            );
      return DisclosureTile(
        initiallyExpanded: initiallyOpen,
        onExpansionChanged: (open) {
          if (open) unawaited(controller.opened());
        },
        dense: true,
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (controller.loading) Text(l10n.chatSessionUsageLoading),
                if (controller.freshness == UsageFreshness.stale)
                  Text(l10n.chatSessionUsageStale),
                if (!controller.loading &&
                    snapshot == null &&
                    controller.freshness == UsageFreshness.unavailable)
                  Text(l10n.chatSessionUsageUnavailable),
                if (snapshot?.model case final model?)
                  SelectableText(l10n.chatSessionUsageModel(model)),
                if (snapshot != null) ...[
                  for (final metric in snapshot.metrics.entries)
                    if (metric.value case final value?)
                      Text('${_metricLabel(l10n, metric.key)}: $value'),
                  if (snapshot.contextEstimated == true)
                    Text(l10n.chatSessionUsageEstimatedContext),
                  if (snapshot.costStatus case final status?)
                    SelectableText(l10n.chatSessionUsageCostStatus(status)),
                ],
                if (controller.failure == UsageFailure.transport)
                  Text(l10n.chatSessionUsageRefreshFailed),
                if (controller.canRefresh)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => unawaited(controller.refresh()),
                      child: Text(l10n.chatSessionUsageRefresh),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

String _metricLabel(AppLocalizations l10n, UsageMetric metric) =>
    switch (metric) {
      UsageMetric.input => l10n.chatSessionUsageInputTokens,
      UsageMetric.output => l10n.chatSessionUsageOutputTokens,
      UsageMetric.reasoning => l10n.chatSessionUsageReasoningTokens,
      UsageMetric.total => l10n.chatSessionUsageTotalTokens,
      UsageMetric.calls => l10n.chatSessionUsageCalls,
      UsageMetric.contextUsed => l10n.chatSessionUsageContextUsed,
      UsageMetric.contextMax => l10n.chatSessionUsageContextCapacity,
      UsageMetric.contextPercent => l10n.chatSessionUsageContextPercent,
      UsageMetric.compressions => l10n.chatSessionUsageCompressions,
      UsageMetric.costUsd => l10n.chatSessionUsageCostUsd,
    };
